#ifndef MEAS_PARAMS_H
#define MEAS_PARAMS_H

#include <stdbool.h>
#include <stdint.h>

/*
 * Tunable parameters of the measurement. Changed over BLE, kept in flash.
 * Without a stored entry the defaults of this firmware (meas_params.c) apply.
 */
struct meas_params {
	uint8_t min_ticks;       /* Ticks needed within window_ms to count as a real flow. 1 = filter off */
	uint16_t window_ms;      /* Length of the slow start check after the first tick */
	uint16_t end_timeout_ms; /* The measurement ends after this time without a tick */
};

enum meas_params_status {
	MEAS_PARAMS_DEFAULT = 0,
	MEAS_PARAMS_CUSTOM = 1,
	MEAS_PARAMS_SAVING = 2,
	MEAS_PARAMS_SAVE_FAILED = 3,
};

/* Load the stored parameters. Call after init_memory_nv(). */
void meas_params_init(void);

/* Callable from ISRs. */
struct meas_params meas_params_get(void);
enum meas_params_status meas_params_get_status(void);

/* Both apply at once and access the flash later, in the system work queue.
 * meas_params_set returns -EINVAL if a value is not allowed. */
int meas_params_set(const struct meas_params *params);
void meas_params_restore_defaults(void);

#endif /* MEAS_PARAMS_H */
