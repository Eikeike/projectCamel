#ifndef BEER_MODE_H
#define BEER_MODE_H

#include <stdbool.h>

/*
 * Beer mode: the display shows "bIEr" instead of "rdy". Changed over BLE, kept
 * in flash.
 */

/* Load the stored setting. Call after init_memory_nv(). */
void beer_mode_init(void);

bool beer_mode_get(void);

/* Applies at once and accesses the flash later, in the system work queue. */
void beer_mode_set(bool enabled);

#endif /* BEER_MODE_H */
