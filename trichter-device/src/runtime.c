#include <stdint.h>
#include <hal/nrf_gpio.h>
#include <hal/nrf_gpiote.h>
#include <gpiote_nrfx.h>
#include <hal/nrf_timer.h>
#include <zephyr/drivers/counter.h>
#include <nrfx_gpiote.h>
#include <zephyr/irq.h>
#include <helpers/nrfx_gppi.h>
#include "runtime.h"
#include "drivers/nrfx_errors.h"
#include "state_machine.h"
#include "tm1637.h"
#include "devicetree_devices.h"
#include "fsm_core.h"
#include "bluetooth.h"
#include "memory.h"
#include "meas_params.h"
#include "beer_mode.h"
#include "zephyr/drivers/gpio.h"
#include "zephyr/kernel.h"
#include "bluetooth_advertising.h"
#include <zephyr/device.h>
#include <zephyr/drivers/sensor.h>
#include <zephyr/kernel.h>
#include <zephyr/sys/printk.h>

#define TICKS_PER_LTR 300
#define MEASUREMENT_TEMP_SAMPLE_COUNT 5
static volatile uint32_t g_timestamps[TICKS_PER_LTR];
static volatile uint16_t g_timestamp_idx_to_write = 0;
static volatile uint32_t g_last_tick = 0; //Last tick seen, also if it was not stored because the buffer is full

#define TIMER_VALUE_MAX 				0xFFFFFFFF

#define ADV_BLINK_TIME_MS				1500
//#define PRINT_TIMESTAMPS_IN_CONSOLE
#define READY_MODE_TIMEOUT_SEC			900 //15min timeout

static uint64_t last_timestamp_blink = 0;
static uint8_t is_running = false;
static bool g_beer_mode_shown = false; //What the display shows in READY
static bool g_valid_calibration = false;

//Copied at the first tick, so that they stay the same during a measurement
static struct meas_params g_run_params;

//From the end of a measurement until READY. Ticks are only counted then, the timestamps still have to be sent
static volatile bool g_run_ended = false;

#define DIAGNOSTICS_NOTIFY_PERIOD_MS	250
static struct measurement_diagnostics g_diagnostics; //Last finished measurement
static struct measurement_diagnostics g_diagnostics_sent;
static int64_t g_diagnostics_sent_at = 0;
//Current measurement
static uint16_t g_discarded_start = 0;
static uint16_t g_discarded_attempts = 0;
static uint16_t g_buffer_full = 0;
static uint32_t g_last_tick_uptime_ms = 0;

static bool start_sent = false;

static K_TIMER_DEFINE(fsm_timer, NULL, NULL);

static void sensor_qualification_handler(struct k_work *work);
K_WORK_DELAYABLE_DEFINE(sensor_qualification_work, sensor_qualification_handler);


void timer_reset();

static CalibrationAttempt g_calib_attempt_notifier;
static int32_t g_measurement_temperature_milli_c = INT32_MIN;

void init_measurement_temperature(void)
{
	const struct device *temp_dev = DEVICE_DT_GET_ANY(nordic_nrf_temp);
	int64_t temperature_sum_milli_c = 0;
	bool samples_valid = true;

	g_measurement_temperature_milli_c = INT32_MIN;

	if (!device_is_ready(temp_dev)) {
		printk("Temperature sensor not ready\n");
		ble_temperature_notifier(g_measurement_temperature_milli_c);
		return;
	}

	for (int sample = 0; sample < MEASUREMENT_TEMP_SAMPLE_COUNT; sample++) {
		struct sensor_value temperature;

		if (sensor_sample_fetch(temp_dev) != 0 ||
		    sensor_channel_get(temp_dev, SENSOR_CHAN_DIE_TEMP, &temperature) != 0) {
			printk("Failed to read measurement temperature sample %d\n",
			       sample + 1);
			samples_valid = false;
			break;
		}

		temperature_sum_milli_c +=
			((int64_t)temperature.val1 * 1000) + (temperature.val2 / 1000);
	}

	if (samples_valid) {
		g_measurement_temperature_milli_c = (int32_t)(
			temperature_sum_milli_c / MEASUREMENT_TEMP_SAMPLE_COUNT);
		printk("Measurement start temperature: %d.%03d C\n",
		       (int)(g_measurement_temperature_milli_c / 1000),
		       (int)(g_measurement_temperature_milli_c % 1000));
	}

	ble_temperature_notifier(g_measurement_temperature_milli_c);
}


static void increment_saturated(uint16_t *counter)
{
	if (*counter < UINT16_MAX) (*counter)++;
}


static void reset_discarded_counters(void)
{
	g_discarded_start = 0;
	g_discarded_attempts = 0;
}


void sensor_triggered_isr(const struct device *dev, struct gpio_callback *cb, unsigned int pins)
{
	if (g_run_ended)
	{
		increment_saturated(&g_diagnostics.after_end);
		return;
	}

	uint32_t now = k_uptime_get_32();
	if (!is_running)
	{
		g_run_params = meas_params_get();
		if (now - g_last_tick_uptime_ms > g_run_params.end_timeout_ms)
		{
			//The ticks discarded before do not belong to this flow
			reset_discarded_counters();
		}
		g_buffer_full = 0;
		timer_reset();
		nrf_timer_task_trigger(NRF_TIMER2, NRF_TIMER_TASK_START); //starts timer in free running mode
		k_work_schedule(&sensor_qualification_work, K_MSEC(g_run_params.window_ms));
		is_running = true;
	}
	g_last_tick_uptime_ms = now;
	g_last_tick = nrf_timer_cc_get(NRF_TIMER2, 1); //Read value on channel 1
	if (g_timestamp_idx_to_write < TICKS_PER_LTR)
	{
		g_timestamps[g_timestamp_idx_to_write] = g_last_tick;
		printk("Sensor pressed at %d\n", g_timestamps[g_timestamp_idx_to_write]);
		g_timestamp_idx_to_write++;
	} else {
		increment_saturated(&g_buffer_full);
	}
}


bool measurement_params_change_allowed(void)
{
	StateID_t state = g_stateMachine.current->id;
	return (state == STATE_IDLE || state == STATE_READY) && !is_running;
}


bool calibration_factor_change_allowed(void)
{
	return measurement_params_change_allowed() ||
	       (g_stateMachine.current->id == STATE_SENDING && !ble_is_sending());
}


/*
Send the diagnostics if they changed. Not from ISRs
*/
static void publish_diagnostics(bool immediately)
{
	unsigned int key = irq_lock();
	struct measurement_diagnostics current = g_diagnostics;
	irq_unlock(key);

	int64_t now = k_uptime_get();
	if (memcmp(&current, &g_diagnostics_sent, sizeof(current)) == 0) return;
	if (!immediately && now - g_diagnostics_sent_at < DIAGNOSTICS_NOTIFY_PERIOD_MS) return;

	g_diagnostics_sent = current;
	g_diagnostics_sent_at = now;
	ble_diagnostics_notifier(&current);
}



void reset_sensor_run_state()
{
    is_running = false;
    g_run_ended = false;
    k_work_cancel_delayable(&sensor_qualification_work);
    g_valid_calibration = false;
}


/*
This is hit window_ms after the very first interrupt, if this is not a detected burst, return like nothing happened
*/
static void sensor_qualification_handler(struct k_work *work)
{
	//Locked, so that no tick comes in between checking, counting and discarding
	unsigned int key = irq_lock();
	uint16_t received = g_timestamp_idx_to_write;
	if (!is_running)
	{
		//Reset in the meantime
		irq_unlock(key);
		return;
	}
	bool qualified = received >= g_run_params.min_ticks;
	if (!qualified)
	{
		g_discarded_start = MIN(g_discarded_start + received, UINT16_MAX);
		increment_saturated(&g_discarded_attempts);
		reset_sensor_run_state();
		timer_reset();
	}
	irq_unlock(key);

	printk("Handler executing with timestamps received = %d\n", received);
	if (qualified)
	{
		if (g_stateMachine.current->id != STATE_CALIBRATING)
		{
			fsm_transition_deferred(STATE_RUNNING);
		} else {
			g_valid_calibration = true;
		}
	}
}


void input_request_state_ready()
{
	if (!ble_is_sending())
	{
		fsm_transition(STATE_READY);
	}
}


void input_request_pairing_mode()
{
	ble_delete_active_connection();
	bluetooth_advertising_start_fast();
}


void input_request_state_calibrating()
{
	fsm_transition(STATE_CALIBRATING);
}


void init_seven_seg()
{
    if (tm1637_init() != TM1637_OK)
    {
        printk("Set up TM1637 failed\n");
    }
}


void timer_reset()
{
	for (uint16_t i = 0; i < TICKS_PER_LTR; ++i)
	{
		g_timestamps[i] = 0;
	}
	g_timestamp_idx_to_write = 0;
	nrf_timer_task_trigger(NRF_TIMER2, NRF_TIMER_TASK_CLEAR);

    for (uint8_t i = 0; i < NRF_TIMER_CC_CHANNEL_COUNT(2); i++) {
        nrf_timer_cc_set(NRF_TIMER2, (nrf_timer_cc_channel_t)i, 0);
    }
    

    for (uint8_t i = 0; i < NRF_TIMER_CC_CHANNEL_COUNT(2); i++) {
        nrf_timer_event_clear(NRF_TIMER2, nrf_timer_compare_event_get(i));
    }
    

    nrf_timer_int_disable(NRF_TIMER2, NRF_TIMER_INT_COMPARE0_MASK |
                                  NRF_TIMER_INT_COMPARE1_MASK |
                                  NRF_TIMER_INT_COMPARE2_MASK |
                                  NRF_TIMER_INT_COMPARE3_MASK |
                                  NRF_TIMER_INT_COMPARE4_MASK |
                                  NRF_TIMER_INT_COMPARE5_MASK);

	nrf_timer_prescaler_set(NRF_TIMER2, NRF_TIMER_FREQ_125kHz);
	nrf_timer_mode_set(NRF_TIMER2, NRF_TIMER_MODE_TIMER);
    nrf_timer_bit_width_set(NRF_TIMER2, NRF_TIMER_BIT_WIDTH_32);
	nrf_timer_shorts_disable(NRF_TIMER2, NRF_TIMER_SHORT_COMPARE1_CLEAR_MASK | NRF_TIMER_SHORT_COMPARE0_CLEAR_MASK);

	printk("Successfully reset timer\n");
}


void on_trichter_startup()
{
	bluetooth_advertising_start_fast();
    fsm_transition_deferred(STATE_READY);
}


void ble_remote_state_dispatch(RemoteState state)
{
	printk("Received to dispatch: %d\n", state);
	if (state >= REMOTE_STATE_CMD_MAX) return;
	switch (state)
	{
		case REMOTE_STATE_CMD_IDLE:
			fsm_transition_deferred(STATE_IDLE);
			break;
		case REMOTE_STATE_CMD_READY:
			input_request_state_ready();
			break;
		case REMOTE_STATE_CMD_CALIB:
			input_request_state_calibrating();
			break;
		default:
			return;
	}
}


uint8_t IdleEntry(void)
{
	tm1637_display_off();
	#ifndef CONFIG_BUTTONLESS
		gpio_pin_set_dt(&led, 1);
	#endif
	g_stateMachine.period_ms = FSM_PERIOD_SLOW_MS;
	return ERR_NONE;
};

uint8_t IdleRun(void) {return ERR_NONE;};


uint8_t IdleExit(void)
{
	g_stateMachine.period_ms = FSM_PERIOD_FAST_MS;
	return ERR_NONE;
} ;


static void display_ready_text(void)
{
	g_beer_mode_shown = beer_mode_get();
	if (g_beer_mode_shown)
	{
		tm1637_display_bier(5);
	} else {
		tm1637_display_ready(2);
	}
}


uint8_t ReadyEntry(void)
{
	display_ready_text();
	k_timer_start(&fsm_timer, K_SECONDS(READY_MODE_TIMEOUT_SEC), K_NO_WAIT);
	reset_sensor_run_state();

	#ifndef CONFIG_BUTTONLESS
	if (!is_ble_connected())
	{
		bluetooth_advertising_start_fast();
	}
	#endif

	g_stateMachine.period_ms = FSM_PERIOD_SLOW_MS;
	return ERR_NONE;
};


uint8_t ReadyRun(void)
{
	//Changed over BLE. Redrawn here, because only the state machine may use the display
	if (beer_mode_get() != g_beer_mode_shown)
	{
		display_ready_text();
	}

	#ifndef CONFIG_BUTTONLESS
	if (!is_ble_connected() && !bluetooth_advertising_is_active())
	{
		bluetooth_advertising_start_fast();
	} else {
		//blinking while advertising
		uint64_t now = k_uptime_get();
		if ((now - last_timestamp_blink) > ADV_BLINK_TIME_MS)
		{
			gpio_pin_toggle_dt(&led);
			last_timestamp_blink = now;
		}
	}
	if (is_ble_connected()) {
		gpio_pin_set_dt(&led, 1); // solid LED when connected
	}
	#endif

	if (k_timer_status_get(&fsm_timer) > 0)
	{
		fsm_transition(STATE_IDLE);
	}
	return ERR_NONE;
};


uint8_t ReadyExit(void)
{
	k_timer_stop(&fsm_timer); //TODO assign fsm_timer to state machine and stop it on each transition request
	#ifndef CONFIG_BUTTONLESS
	bluetooth_advertising_stop();
	#endif
	return ERR_NONE;
};


uint8_t RunningEntry(void)
{
	init_measurement_temperature();
	bluetooth_advertising_stop();
	g_stateMachine.period_ms = FSM_PERIOD_FAST_MS;
	return ERR_NONE;
};


uint8_t RunningRun(void)
{
	uint32_t current_timestamp = TIMER_VALUE_MAX;
	//Read before the capture. A tick in between would otherwise be newer than current_timestamp and diff would underflow
	uint32_t last_tick = g_last_tick;

	nrf_timer_task_trigger(NRF_TIMER2, NRF_TIMER_TASK_CAPTURE0); //sensor data on channel 1, task on channel 0
	current_timestamp = nrf_timer_cc_get(NRF_TIMER2, 0); //Capture is done via PPI
	//printk("Got timerValue %d\n" , current_timestamp);

	uint64_t uS = current_timestamp * TIMER_TICK_DURATION_US; //timetamp to microseconds (1 step = 8uS)
	uint8_t digits[4];
	digits[0] = (uint8_t)(uS / 10000000) % 10; //10sec
	digits[1] = (uint8_t)(uS / 1000000) % 10; //1sec
	digits[2] = (uint8_t)(uS / 100000) % 10; //100ms
	digits[3] = (uint8_t)(uS / 10000) % 10; //10ms

	tm1637_display_digits(digits, 4, TM1637_BRIGHTNESS_HIGH, 1);

	if (g_timestamp_idx_to_write > 0)
	{
		uint32_t diff = current_timestamp - last_tick;
		//printk("Diffed to %d\n", diff);
		
		if (diff  >= TIMER_TICKS_FROM_MS(g_run_params.end_timeout_ms))
		{
			fsm_transition(STATE_SENDING);
		}
	}
	
	return ERR_NONE;
};


uint8_t RunningExit(void)
{
	unsigned int key = irq_lock();
	nrf_timer_task_trigger(NRF_TIMER2, NRF_TIMER_TASK_STOP);
	is_running = false;
	g_run_ended = true;
	g_diagnostics = (struct measurement_diagnostics) {
		.discarded_start = g_discarded_start,
		.discarded_attempts = g_discarded_attempts,
		.after_end = 0,
		.buffer_full = g_buffer_full,
	};
	reset_discarded_counters();
	irq_unlock(key);
	printk("Called RunningExit\n");
	return ERR_NONE;
};

uint8_t CalibEntry(void)
{
	tm1637_display_cal(5);
	g_run_params = meas_params_get();
	timer_reset();
	g_calib_attempt_notifier(false);
	g_stateMachine.period_ms = FSM_PERIOD_FAST_MS;
	g_valid_calibration = false;
	return ERR_NONE;
};


uint8_t CalibRun(void)
{
	uint32_t current_timestamp = TIMER_VALUE_MAX;
	uint32_t last_tick = g_last_tick; //Before the capture, see RunningRun
	
	nrf_timer_task_trigger(NRF_TIMER2, NRF_TIMER_TASK_CAPTURE0); //sensor data on channel 1, task on channel 0
	current_timestamp = nrf_timer_cc_get(NRF_TIMER2, 0); //Capture is done via PPI
	if (g_timestamp_idx_to_write >= g_run_params.min_ticks)
	{
		uint8_t digits[4];
		digits[3] = (uint8_t)g_timestamp_idx_to_write % 10; //1
		digits[2] = (uint8_t)(g_timestamp_idx_to_write / 10) % 10; //10
		digits[1] = (uint8_t)(g_timestamp_idx_to_write / 100) % 10; //100
		digits[0] = (uint8_t)(g_timestamp_idx_to_write / 1000) % 10; //1000

		tm1637_display_digits(digits, 4, TM1637_BRIGHTNESS_MID, 5); //dot at 5 = no dot
		uint32_t diff = current_timestamp - last_tick;
		printk("Diffed to %d\n", diff);
		
		if (diff  >= TIMER_TICKS_FROM_MS(g_run_params.end_timeout_ms))
		{
			global_calibration_value = g_timestamp_idx_to_write;
			fsm_transition(STATE_READY);
		}
	}
	return ERR_NONE;
};


uint8_t CalibExit(void)
{
	is_running = false;
	nrf_timer_task_trigger(NRF_TIMER2, NRF_TIMER_TASK_STOP);
	reset_discarded_counters();
	bool valid_calib_attempt = g_valid_calibration && global_calibration_value <= CALIBRATION_FACTOR_MAX && global_calibration_value >= CALIBRATION_FACTOR_MIN;
	g_calib_attempt_notifier(valid_calib_attempt);
	if (valid_calib_attempt)
	{
		save_counter_ram_to_rom();
	}
	return ERR_NONE;
};


#ifdef PRINT_TIMESTAMPS_IN_CONSOLE
void print_all_timestamps()
{

	printk("================ALL TIMESTAMPS==================\n");
	printk("[");
	for (int i = 0; i < g_timestamp_idx_to_write; i++)
	{
		uint8_t *b = (uint8_t *)&g_timestamps[i];
		printk("%d, ", g_timestamps[i]);
		k_msleep(8);
	}
	printk("]");
}
#endif


uint8_t SendingEntry(void)
{
	uint32_t highest_stamp = g_timestamps[g_timestamp_idx_to_write - 1];
	printk("Highest timestamp at %d\n", highest_stamp);
	uint32_t ms = (highest_stamp * TIMER_TICK_DURATION_US) / 1000;
	uint8_t digits[4];
	digits[0] = (ms / 10000) % 10; // 10 s
	digits[1] = (ms / 1000)  % 10; // 1 s
	digits[2] = (ms / 100)   % 10; // 100 ms
	digits[3] = (ms / 10)    % 10; // 10 ms
	printk("Highest timestamp in digits: %d %d. %d %d\n", digits[0], digits[1], digits[2], digits[3]);

	tm1637_display_digits(digits, 4, 7, 1);
	//start a 10s timer
	k_timer_start(&fsm_timer, K_SECONDS(30), K_NO_WAIT);

	//Before the timestamps, so that the app has them when it shows the result
	publish_diagnostics(true);

	#ifdef PRINT_TIMESTAMPS_IN_CONSOLE
	print_all_timestamps();
	#endif
	return ERR_NONE;
};


uint8_t SendingRun(void)
{
	if (is_ble_connected())
	{
		//call bluetooth function that takes an array of uint32 and chunks it according to the current MTU and sends it
		if (!start_sent)
		{
			int ret = 0;
			ret = ble_prepare_send(g_timestamps, g_timestamp_idx_to_write);
			if (ret == 0)
			{
				ret = ble_send_start();
				if (ret != 0)
				{
					printk("BLE start error\n");
					start_sent = 0;
					return ERR_API;
				} else {
					start_sent = true;
				}
			}
		} else {
			if (ble_is_sending())
			{
				int err = ble_send_chunk();
				if (err)
				{
					if (err != 0)
					{
						printk("BLE send chunk error\n");
						start_sent = false;
						return ERR_API;
					}
				}
			}
		}
	};
	publish_diagnostics(false);
	if (k_timer_status_get(&fsm_timer) > 0)
	{
		fsm_transition(STATE_READY);
	}
	return ERR_NONE;
}

uint8_t SendingExit(void)
{
	start_sent = false;
	publish_diagnostics(true);
	k_timer_stop(&fsm_timer);
	return ERR_NONE;
};

uint8_t ErrorEntry(void){
	tm1637_display_error_message(5);
	return ERR_NONE;
};
uint8_t ErrorRun(void){return ERR_NONE;};
uint8_t ErrorExit(void){return ERR_NO_IMPL;};


void calib_attempt_register_notifier(CalibrationAttempt notifier)
{
	g_calib_attempt_notifier = notifier;
};