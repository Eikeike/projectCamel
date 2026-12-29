#include <errno.h>
#include <zephyr/kernel.h>
#include <zephyr/sys/printk.h>
#include "meas_params.h"
#include "memory.h"

#define MEAS_PARAMS_VERSION		1

#define MIN_TICKS_MIN			1
#define MIN_TICKS_MAX			20
#define WINDOW_MS_MIN			50
#define WINDOW_MS_MAX			2000
#define END_TIMEOUT_MS_MIN		500
#define END_TIMEOUT_MS_MAX		10000
/* RUNNING starts up to one slow FSM period after the window. The timeout must
 * not already be over by then. */
#define END_TIMEOUT_MARGIN_MS	500

/* Layout in flash. Increase the version when it changes. */
struct stored_params {
	uint8_t version;
	uint8_t min_ticks;
	uint16_t window_ms;
	uint16_t end_timeout_ms;
} __packed;

static const struct meas_params DEFAULTS = {
	.min_ticks = 3,
	.window_ms = 150,
	.end_timeout_ms = 1000,
};

static struct k_spinlock lock;
static struct meas_params active = DEFAULTS;
static enum meas_params_status status = MEAS_PARAMS_DEFAULT;
static uint32_t generation;

static void save_handler(struct k_work *work);
static K_WORK_DEFINE(save_work, save_handler);


static bool is_valid(const struct meas_params *p)
{
	return p->min_ticks >= MIN_TICKS_MIN && p->min_ticks <= MIN_TICKS_MAX &&
	       p->window_ms >= WINDOW_MS_MIN && p->window_ms <= WINDOW_MS_MAX &&
	       p->end_timeout_ms >= END_TIMEOUT_MS_MIN && p->end_timeout_ms <= END_TIMEOUT_MS_MAX &&
	       p->end_timeout_ms >= p->window_ms + END_TIMEOUT_MARGIN_MS;
}


static bool is_default(const struct meas_params *p)
{
	return p->min_ticks == DEFAULTS.min_ticks &&
	       p->window_ms == DEFAULTS.window_ms &&
	       p->end_timeout_ms == DEFAULTS.end_timeout_ms;
}


void meas_params_init(void)
{
	struct stored_params stored;
	int len = memory_read(MEAS_PARAMS_ID, &stored, sizeof(stored));

	if (len != sizeof(stored) || stored.version != MEAS_PARAMS_VERSION) {
		return;
	}

	struct meas_params params = {
		.min_ticks = stored.min_ticks,
		.window_ms = stored.window_ms,
		.end_timeout_ms = stored.end_timeout_ms,
	};
	if (!is_valid(&params)) {
		printk("Stored measurement parameters are invalid, using defaults\n");
		return;
	}
	active = params;
	status = is_default(&params) ? MEAS_PARAMS_DEFAULT : MEAS_PARAMS_CUSTOM;
}


struct meas_params meas_params_get(void)
{
	k_spinlock_key_t key = k_spin_lock(&lock);
	struct meas_params params = active;
	k_spin_unlock(&lock, key);
	return params;
}


enum meas_params_status meas_params_get_status(void)
{
	return status;
}


static void apply(const struct meas_params *params)
{
	k_spinlock_key_t key = k_spin_lock(&lock);
	active = *params;
	status = MEAS_PARAMS_SAVING;
	generation++;
	k_spin_unlock(&lock, key);

	k_work_submit(&save_work);
}


int meas_params_set(const struct meas_params *params)
{
	if (!is_valid(params)) {
		return -EINVAL;
	}
	apply(params);
	return 0;
}


void meas_params_restore_defaults(void)
{
	apply(&DEFAULTS);
}


static void save_handler(struct k_work *work)
{
	ARG_UNUSED(work);

	k_spinlock_key_t key = k_spin_lock(&lock);
	struct meas_params params = active;
	uint32_t saved_generation = generation;
	k_spin_unlock(&lock, key);

	int err;
	bool defaults = is_default(&params);
	if (defaults) {
		/* No entry instead of a copy, so that a later firmware can bring
		 * better defaults. */
		err = memory_delete(MEAS_PARAMS_ID);
	} else {
		struct stored_params stored = {
			.version = MEAS_PARAMS_VERSION,
			.min_ticks = params.min_ticks,
			.window_ms = params.window_ms,
			.end_timeout_ms = params.end_timeout_ms,
		};
		err = memory_write(MEAS_PARAMS_ID, &stored, sizeof(stored));
	}
	if (err < 0) {
		printk("Saving measurement parameters failed: %d\n", err);
	}

	key = k_spin_lock(&lock);
	/* Changed again in the meantime: this work item runs once more. */
	if (saved_generation == generation) {
		if (err < 0) {
			status = MEAS_PARAMS_SAVE_FAILED;
		} else if (defaults) {
			status = MEAS_PARAMS_DEFAULT;
		} else {
			status = MEAS_PARAMS_CUSTOM;
		}
	}
	k_spin_unlock(&lock, key);
}
