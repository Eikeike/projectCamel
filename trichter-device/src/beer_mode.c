#include <stdint.h>
#include <zephyr/kernel.h>
#include <zephyr/sys/atomic.h>
#include <zephyr/sys/printk.h>
#include "beer_mode.h"
#include "memory.h"

static atomic_t active = ATOMIC_INIT(0);

static void save_handler(struct k_work *work);
static K_WORK_DEFINE(save_work, save_handler);


void beer_mode_init(void)
{
	uint8_t stored;

	if (memory_read(BEER_MODE_ID, &stored, sizeof(stored)) == sizeof(stored)) {
		atomic_set(&active, stored == 1);
	}
}


bool beer_mode_get(void)
{
	return atomic_get(&active) != 0;
}


void beer_mode_set(bool enabled)
{
	atomic_set(&active, enabled);
	/* If the handler is already running, it runs once more. */
	k_work_submit(&save_work);
}


static void save_handler(struct k_work *work)
{
	ARG_UNUSED(work);

	const uint8_t stored = beer_mode_get();
	int err = memory_write(BEER_MODE_ID, &stored, sizeof(stored));
	if (err < 0) {
		printk("Saving beer mode failed: %d\n", err);
	}
}
