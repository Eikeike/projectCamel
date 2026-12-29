#ifndef APPL_MEMORY_H
#define APPL_MEMORY_H

#include <stdint.h>
#include <zephyr/kvss/nvs.h>

/*MEMORY ID DEFINITIONS*/
#define CALIBRATION_VALUE_ID    1
#define MEAS_PARAMS_ID          2
#define BEER_MODE_ID            3


/*MEMORY GLOBAL RAM DATA DEFINITIONS*/
extern uint32_t global_calibration_value;
void save_counter_ram_to_rom();
int init_memory_nv();
int initialize_and_mount_fs(struct nvs_fs *filesys, const struct device *device, const off_t offset, const uint16_t partition_size);
int read_counter_from_rom(uint16_t *counter_value);

/*Calibration factor = ticks for 500 ml*/
#define CALIBRATION_FACTOR_MIN  100
#define CALIBRATION_FACTOR_MAX  400
/*The stored factor, or the one in use if none is stored*/
uint16_t calibration_factor_get(void);
/*Writes the flash later, in the system work queue. calibration_factor_get returns the new value once it is stored*/
void calibration_factor_set(uint16_t factor);

/*Access to a single entry. Negative return value = error*/
int memory_read(uint16_t id, void *data, size_t len);
int memory_write(uint16_t id, const void *data, size_t len);
int memory_delete(uint16_t id);

#endif //APPL_MEMORY_H