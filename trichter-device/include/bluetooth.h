#ifndef TRICHTER_BLUETOOTH_H
#define TRICHTER_BLUETOOTH_H
#include <stdbool.h>
#include <stdint.h>
#include "state_machine.h"


int init_ble(uint8_t timer_tick_duration);

int ble_send_start();
bool is_ble_connected();
int ble_send_chunk();
int ble_prepare_send(uint32_t *data_buffer, const uint32_t num_elements);
bool ble_is_sending();
void delete_all_connections();

typedef enum RemoteState {
    REMOTE_STATE_CMD_IDLE,
    REMOTE_STATE_CMD_READY,
    REMOTE_STATE_CMD_CALIB,
    REMOTE_STATE_CMD_MAX
} RemoteState;

typedef void (*RemoteStateInputHandler)(RemoteState);
void ble_register_state_input_handler(RemoteStateInputHandler handler);
void ble_state_notifier(StateID_t state);
void ble_calibration_attempt_notifier(bool success);
void ble_temperature_notifier(int32_t temperature_milli_c);

//Where ticks of the last measurement got lost. Sent as is over BLE (little endian)
struct measurement_diagnostics {
    uint16_t discarded_start;       //Ticks discarded by the slow start check
    uint16_t discarded_attempts;    //How often the slow start check discarded ticks
    uint16_t after_end;             //Ticks between the end of the measurement and the next READY
    uint16_t buffer_full;           //Ticks that did not fit into the buffer
};
void ble_diagnostics_notifier(const struct measurement_diagnostics *diagnostics);

#endif //TRICHTER_BLUETOOTH_H