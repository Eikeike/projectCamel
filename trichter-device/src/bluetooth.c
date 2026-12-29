#include <stdint.h>
#include <zephyr/kernel.h>
#include <zephyr/kernel_structs.h>
#include <zephyr/sys/printk.h>
#include <zephyr/bluetooth/bluetooth.h>
#include <zephyr/bluetooth/conn.h>
#include <zephyr/bluetooth/gatt.h>
#include <zephyr/bluetooth/uuid.h>
#include <zephyr/drivers/flash.h>
#include <zephyr/storage/flash_map.h>
#include <zephyr/settings/settings.h>
#include <zephyr/sys/byteorder.h>
#include "bluetooth.h"
#include "state_machine.h"
#include "memory.h"
#include "bluetooth_common.h"
#include "bluetooth_advertising.h"
#include "meas_params.h"
#include "beer_mode.h"
#include "runtime.h"

#define MAX_TIMESTAMPS          300
#define CHUNK_SIZE              10
#define MAX_INDICATION_RETRIES  3
#define INDICATION_TIMEOUT_MS   5000
#define MAX_SDU_SIZE_BYTE       243 //247 MTU - 4 byte header
#define COUNT_BYTES(num)        (num * sizeof(uint32_t))

static bool g_is_connected = false;

static uint8_t g_timer_tick_duration = 0;

static uint8_t indication_retry_count = 0;
static struct bt_gatt_indicate_params last_ind_params;

K_SEM_DEFINE(indication_sem, 0, 1);

// Work Queue Stuff
K_THREAD_STACK_DEFINE(retry_work_stack, 512);
struct k_work_q retry_work;
struct k_work work; // For retry

enum transmission_flags {
    TX_FLAG_START = 0xAA,
    TX_FLAG_DATA = 0xBB,
    TX_FLAG_END = 0xCC
};

static struct nvs_fs fs_ble;

#define NVS_PARTITION_BLE           storage_partition_ble
#define NVS_PARTITION_DEVICE_BLE    FIXED_PARTITION_DEVICE(NVS_PARTITION_BLE)
#define NVS_PARTITION_OFFSET_BLE    FIXED_PARTITION_OFFSET(NVS_PARTITION_BLE)
#define NVS_PARTITION_SIZE_BLE      FIXED_PARTITION_SIZE(NVS_PARTITION_BLE)

//Header
#pragma pack(push, 1)
struct  ble_packet_header {
    uint8_t flag;           // Packet type flag
    uint16_t chunk_index;   // Current chunk number
    uint8_t data_size_bytes;     // Size of one chunk in byte (= Number of timestamps * 4)
};

//Data Package buffer
struct ble_transmission_packet {
    struct ble_packet_header header;
    uint32_t *data_buff;        // Pointing to a location within bulk_data_service.timestamps
};
#pragma pack(pop)

//Datastructure for Characteristic holding the data
struct bulk_data_service {
    uint8_t timestamp_bytes[COUNT_BYTES(MAX_TIMESTAMPS)];
    uint16_t count;        // Number of valid timestamps
    uint16_t idx_to_send;   // Index of next timestamp to send
    bool transmission_active;
    struct bt_conn *current_conn;
    uint16_t sdu_size;
};

//Actual Characteristic holding the data
static struct bulk_data_service g_bulk_service = {
    .count = 0,
    .idx_to_send = 0,
    .transmission_active = false,
    .current_conn = NULL,
    .sdu_size = 16 //23 = default MTU, minus header size (4byte) yields 19byte --> 16 is next one div by 4
};

static struct bt_gatt_indicate_params ind_params;
static uint8_t tx_buffer[sizeof(struct ble_packet_header) + MAX_SDU_SIZE_BYTE];

static StateID_t g_remote_state;
static int32_t g_temperature_milli_c = INT32_MIN;
static struct measurement_diagnostics g_diagnostics;
bool g_is_valid_calibration_attempt = false;

//Measurement parameters. Write: command, then for SET the values. Read: status, then the values
#define PARAMS_CMD_SET              0x01
#define PARAMS_CMD_RESTORE_DEFAULTS 0x02
#define PARAMS_PACKET_SIZE          6   //command or status (1), min_ticks (1), window_ms (2), end_timeout_ms (2)

static struct bt_uuid_128 custom_service_uuid = BT_UUID_INIT_128(BT_UUID_CUSTOM_SERVICE_VAL);
static struct bt_uuid_128 drinking_char_uuid = BT_UUID_INIT_128(BT_UUID_ARRAY_CHARACTERISTIC_VAL);
static struct bt_uuid_128 time_constant_char_uuid = BT_UUID_INIT_128(BT_UUID_CALIB_CHAR_VAL);
static struct bt_uuid_128 remote_state_char_uuid = BT_UUID_INIT_128(BT_UUID_REMOTE_STATE_CHAR_VAL);
static struct bt_uuid_128 temperature_char_uuid = BT_UUID_INIT_128(BT_UUID_TEMPERATURE_CHAR_VAL);
static struct bt_uuid_128 diagnostics_char_uuid = BT_UUID_INIT_128(BT_UUID_DIAGNOSTICS_CHAR_VAL);
static struct bt_uuid_128 meas_params_char_uuid = BT_UUID_INIT_128(BT_UUID_MEAS_PARAMS_CHAR_VAL);
static struct bt_uuid_128 beer_mode_char_uuid = BT_UUID_INIT_128(BT_UUID_BEER_MODE_CHAR_VAL);
static struct bt_uuid_128 calib_factor_char_uuid = BT_UUID_INIT_128(BT_UUID_CALIB_FACTOR_CHAR_VAL);

static RemoteStateInputHandler g_remote_input_handler = NULL;

void ble_state_notifier(StateID_t state);

static void ccc_cfg_changed(const struct bt_gatt_attr *attr, uint16_t value)
{
    bool indicate_enabled = (value == BT_GATT_CCC_INDICATE);
    bool notify_enabled = (value == BT_GATT_CCC_NOTIFY);
    
    printk("CCC Change: Value 0x%04x (Indicate: %d, Notify: %d)\n", value, indicate_enabled, notify_enabled);

    if (!indicate_enabled && !notify_enabled) {
        if (g_bulk_service.transmission_active) {
            printk("CCC disabled: Stopping transmission and releasing semaphore.\n");
            g_bulk_service.transmission_active = false;
            k_sem_give(&indication_sem); 
        }
    }
}

// GATT callbacks
void ble_register_state_input_handler(RemoteStateInputHandler handler)
{
    if (handler != NULL) {
        g_remote_input_handler = handler;
    }
}

static ssize_t write_remote_state(struct bt_conn *conn,
                                  const struct bt_gatt_attr *attr,
                                  const void *buf, uint16_t len,
                                  uint16_t offset, uint8_t flags)
{
    if (len != sizeof(uint8_t)) {
        return BT_GATT_ERR(BT_ATT_ERR_INVALID_ATTRIBUTE_LEN);
    }
    
    RemoteState state = (RemoteState)(*((const uint8_t *)buf));
    if (g_remote_input_handler) {
        g_remote_input_handler(state);
    }

    return len;
}

static ssize_t read_remote_state(struct bt_conn *conn,
                                 const struct bt_gatt_attr *attr,
                                 void *buf, uint16_t len, uint16_t offset)
{
    return bt_gatt_attr_read(conn, attr, buf, len, offset,
                             &g_remote_state, sizeof(g_remote_state));
}

static void indication_retry_handler(struct k_work *work)
{
    printk("Retrying :(\n");
    if (!g_is_connected || !g_bulk_service.current_conn) {
        printk("Retry aborted: Disconnected\n");
        return;
    }
    int err = bt_gatt_indicate(g_bulk_service.current_conn, &last_ind_params);
    if (err) {
        printk("Retry failed to start: %d\n", err);
    }
}

static ssize_t read_custom(struct bt_conn *conn,
                           const struct bt_gatt_attr *attr,
                           void *buf, uint16_t len, uint16_t offset)
{
    const char *value = attr->user_data;
    return bt_gatt_attr_read(conn, attr, buf, len, offset, value, strlen(value));
}

void mtu_updated(struct bt_conn *conn, uint16_t tx, uint16_t rx)
{
    printk("Updated MTU: TX: %d RX: %d bytes\n", tx, rx);
    g_bulk_service.sdu_size = MIN(tx, rx) - sizeof(struct ble_packet_header) - 3;
}

static struct bt_gatt_cb gatt_callbacks = {
    .att_mtu_updated = mtu_updated
};

static ssize_t read_time_constant(struct bt_conn *conn,
                                const struct bt_gatt_attr *attr,
                                void *buf, uint16_t len, uint16_t offset)
{
    return bt_gatt_attr_read(conn, attr, buf, len, offset,
                             &g_timer_tick_duration, sizeof(g_timer_tick_duration));
}

static ssize_t read_temperature(struct bt_conn *conn,
                               const struct bt_gatt_attr *attr,
                               void *buf, uint16_t len, uint16_t offset)
{
    return bt_gatt_attr_read(conn, attr, buf, len, offset,
                             &g_temperature_milli_c,
                             sizeof(g_temperature_milli_c));
}

static ssize_t read_diagnostics(struct bt_conn *conn,
                                const struct bt_gatt_attr *attr,
                                void *buf, uint16_t len, uint16_t offset)
{
    return bt_gatt_attr_read(conn, attr, buf, len, offset,
                             &g_diagnostics, sizeof(g_diagnostics));
}

static ssize_t read_meas_params(struct bt_conn *conn,
                                const struct bt_gatt_attr *attr,
                                void *buf, uint16_t len, uint16_t offset)
{
    const struct meas_params params = meas_params_get();
    uint8_t packet[PARAMS_PACKET_SIZE];

    packet[0] = meas_params_get_status();
    packet[1] = params.min_ticks;
    sys_put_le16(params.window_ms, &packet[2]);
    sys_put_le16(params.end_timeout_ms, &packet[4]);
    return bt_gatt_attr_read(conn, attr, buf, len, offset, packet, sizeof(packet));
}

static ssize_t write_meas_params(struct bt_conn *conn,
                                 const struct bt_gatt_attr *attr,
                                 const void *buf, uint16_t len,
                                 uint16_t offset, uint8_t flags)
{
    const uint8_t *packet = buf;

    if (offset != 0) {
        return BT_GATT_ERR(BT_ATT_ERR_INVALID_OFFSET);
    }
    if (len < 1) {
        return BT_GATT_ERR(BT_ATT_ERR_INVALID_ATTRIBUTE_LEN);
    }
    if (!measurement_params_change_allowed()) {
        return BT_GATT_ERR(BT_ATT_ERR_WRITE_REQ_REJECTED);
    }

    switch (packet[0]) {
    case PARAMS_CMD_SET: {
        if (len != PARAMS_PACKET_SIZE) {
            return BT_GATT_ERR(BT_ATT_ERR_INVALID_ATTRIBUTE_LEN);
        }
        const struct meas_params params = {
            .min_ticks = packet[1],
            .window_ms = sys_get_le16(&packet[2]),
            .end_timeout_ms = sys_get_le16(&packet[4]),
        };
        if (meas_params_set(&params) != 0) {
            return BT_GATT_ERR(BT_ATT_ERR_OUT_OF_RANGE);
        }
        break;
    }
    case PARAMS_CMD_RESTORE_DEFAULTS:
        if (len != 1) {
            return BT_GATT_ERR(BT_ATT_ERR_INVALID_ATTRIBUTE_LEN);
        }
        meas_params_restore_defaults();
        break;
    default:
        return BT_GATT_ERR(BT_ATT_ERR_OUT_OF_RANGE);
    }
    return len;
}

//Beer mode: one byte, 0 = off, 1 = on
static ssize_t read_beer_mode(struct bt_conn *conn,
                              const struct bt_gatt_attr *attr,
                              void *buf, uint16_t len, uint16_t offset)
{
    const uint8_t enabled = beer_mode_get();

    return bt_gatt_attr_read(conn, attr, buf, len, offset, &enabled, sizeof(enabled));
}

static ssize_t write_beer_mode(struct bt_conn *conn,
                               const struct bt_gatt_attr *attr,
                               const void *buf, uint16_t len,
                               uint16_t offset, uint8_t flags)
{
    const uint8_t *enabled = buf;

    if (offset != 0) {
        return BT_GATT_ERR(BT_ATT_ERR_INVALID_OFFSET);
    }
    if (len != sizeof(*enabled)) {
        return BT_GATT_ERR(BT_ATT_ERR_INVALID_ATTRIBUTE_LEN);
    }
    if (*enabled > 1) {
        return BT_GATT_ERR(BT_ATT_ERR_OUT_OF_RANGE);
    }
    //Writes the flash, like the measurement parameters
    if (!measurement_params_change_allowed()) {
        return BT_GATT_ERR(BT_ATT_ERR_WRITE_REQ_REJECTED);
    }
    beer_mode_set(*enabled == 1);
    return len;
}

//Calibration factor: ticks for 500 ml, uint16
static ssize_t read_calib_factor(struct bt_conn *conn,
                                 const struct bt_gatt_attr *attr,
                                 void *buf, uint16_t len, uint16_t offset)
{
    uint8_t packet[sizeof(uint16_t)];

    sys_put_le16(calibration_factor_get(), packet);
    return bt_gatt_attr_read(conn, attr, buf, len, offset, packet, sizeof(packet));
}

static ssize_t write_calib_factor(struct bt_conn *conn,
                                  const struct bt_gatt_attr *attr,
                                  const void *buf, uint16_t len,
                                  uint16_t offset, uint8_t flags)
{
    if (offset != 0) {
        return BT_GATT_ERR(BT_ATT_ERR_INVALID_OFFSET);
    }
    if (len != sizeof(uint16_t)) {
        return BT_GATT_ERR(BT_ATT_ERR_INVALID_ATTRIBUTE_LEN);
    }
    const uint16_t factor = sys_get_le16(buf);
    if (factor < CALIBRATION_FACTOR_MIN || factor > CALIBRATION_FACTOR_MAX) {
        return BT_GATT_ERR(BT_ATT_ERR_OUT_OF_RANGE);
    }
    if (!calibration_factor_change_allowed()) {
        return BT_GATT_ERR(BT_ATT_ERR_WRITE_REQ_REJECTED);
    }
    calibration_factor_set(factor);
    return len;
}

/* Define custom service */
BT_GATT_SERVICE_DEFINE(custom_svc,
    BT_GATT_PRIMARY_SERVICE(&custom_service_uuid),                                /*Index 0*/
    
    /* Drinking Speed Characteristic */
    BT_GATT_CHARACTERISTIC(&drinking_char_uuid.uuid,                              /*Index 1-2 (2 is the value)*/
                           BT_GATT_CHRC_INDICATE,
                           BT_GATT_PERM_NONE ,
                           NULL, NULL, NULL),
                           
    // FIX: Hier ccc_cfg_changed registrieren!
    BT_GATT_CCC(ccc_cfg_changed, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE),         /*Index 3*/

    /* Time Calibration characteristic */
    BT_GATT_CHARACTERISTIC(&time_constant_char_uuid.uuid,                         /*Index 4-5 (5 is the value)*/
                           BT_GATT_CHRC_READ | BT_GATT_CHRC_NOTIFY,
                           BT_GATT_PERM_READ,
                           read_time_constant, NULL, NULL),
                           
    BT_GATT_DESCRIPTOR(&drinking_char_uuid.uuid,                                  /*Index 6*/
                       BT_GATT_PERM_READ,
                       read_custom, NULL,
                       "Drinking Speed Service"),
                       
    // FIX: Hier optional auch ccc_cfg_changed
    BT_GATT_CCC(ccc_cfg_changed, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE),         /*Index 7*/
    
    /* Remote State Characteristic*/
    BT_GATT_CHARACTERISTIC(&remote_state_char_uuid.uuid,                          /*Index 8-9 (9 is the value)*/
                           BT_GATT_CHRC_READ | BT_GATT_CHRC_WRITE | BT_GATT_CHRC_NOTIFY,
                           BT_GATT_PERM_READ | BT_GATT_PERM_WRITE,
                           read_remote_state, write_remote_state, &g_remote_state),
                           
    // FIX: Hier ccc_cfg_changed
    BT_GATT_CCC(ccc_cfg_changed, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE),         /*Index 10*/

    /* Temperature characteristic */
    BT_GATT_CHARACTERISTIC(&temperature_char_uuid.uuid,
                           BT_GATT_CHRC_READ | BT_GATT_CHRC_NOTIFY,
                           BT_GATT_PERM_READ,
                           read_temperature, NULL, NULL),                         /*Index 11-12 (12 is the value)*/
    BT_GATT_CCC(ccc_cfg_changed, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE),         /*Index 13*/

    /* Diagnostics characteristic. No ccc_cfg_changed: it would stop a running transmission on unsubscribe */
    BT_GATT_CHARACTERISTIC(&diagnostics_char_uuid.uuid,                           /*Index 14-15 (15 is the value)*/
                           BT_GATT_CHRC_READ | BT_GATT_CHRC_NOTIFY,
                           BT_GATT_PERM_READ,
                           read_diagnostics, NULL, NULL),
    BT_GATT_CCC(NULL, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE),                    /*Index 16*/

    /* Measurement parameters characteristic */
    BT_GATT_CHARACTERISTIC(&meas_params_char_uuid.uuid,                           /*Index 17-18 (18 is the value)*/
                           BT_GATT_CHRC_READ | BT_GATT_CHRC_WRITE,
                           BT_GATT_PERM_READ | BT_GATT_PERM_WRITE,
                           read_meas_params, write_meas_params, NULL),

    /* Beer mode characteristic */
    BT_GATT_CHARACTERISTIC(&beer_mode_char_uuid.uuid,                             /*Index 19-20 (20 is the value)*/
                           BT_GATT_CHRC_READ | BT_GATT_CHRC_WRITE,
                           BT_GATT_PERM_READ | BT_GATT_PERM_WRITE,
                           read_beer_mode, write_beer_mode, NULL),

    /* Calibration factor characteristic */
    BT_GATT_CHARACTERISTIC(&calib_factor_char_uuid.uuid,                          /*Index 21-22 (22 is the value)*/
                           BT_GATT_CHRC_READ | BT_GATT_CHRC_WRITE,
                           BT_GATT_PERM_READ | BT_GATT_PERM_WRITE,
                           read_calib_factor, write_calib_factor, NULL)
);


void ble_state_notifier(StateID_t state)
{
    g_remote_state = state;

    if (!g_is_connected || !g_bulk_service.current_conn) {
        return;
    }
    int combined_state = g_remote_state | (g_is_valid_calibration_attempt ? 0x80 : 0x0);
    bt_gatt_notify(g_bulk_service.current_conn,
                   &custom_svc.attrs[9],
                   &combined_state,
                   sizeof(combined_state));
}

void ble_calibration_attempt_notifier(bool success)
{
    g_is_valid_calibration_attempt = success;
}

void ble_temperature_notifier(int32_t temperature_milli_c)
{
    g_temperature_milli_c = temperature_milli_c;

    if (!g_is_connected || !g_bulk_service.current_conn) {
        return;
    }

    bt_gatt_notify(g_bulk_service.current_conn,
                   &custom_svc.attrs[12],
                   &g_temperature_milli_c,
                   sizeof(g_temperature_milli_c));
}

void ble_diagnostics_notifier(const struct measurement_diagnostics *diagnostics)
{
    g_diagnostics = *diagnostics;

    if (!g_is_connected || !g_bulk_service.current_conn) {
        return;
    }

    bt_gatt_notify(g_bulk_service.current_conn,
                   &custom_svc.attrs[15],
                   &g_diagnostics,
                   sizeof(g_diagnostics));
}

// Connection callbacks
static void connected(struct bt_conn *conn, uint8_t err)
{
    if (err) {
        printk("Connection failed (err 0x%02x)\n", err);
        return;
    }
    
    printk("Connected\n");
    if (g_is_connected) {
        bt_conn_disconnect(conn, BT_HCI_ERR_CONN_LIMIT_EXCEEDED);
        return;
    }
    g_is_connected = true;
    g_bulk_service.current_conn = bt_conn_ref(conn);
    bluetooth_advertising_stop();
}

void ble_delete_active_connection()
{
    if (g_bulk_service.current_conn && g_is_connected) {
        bt_conn_disconnect(g_bulk_service.current_conn, BT_HCI_ERR_REMOTE_USER_TERM_CONN);
    }
}


static void disconnected(struct bt_conn *conn, uint8_t reason)
{
    printk("Disconnected (reason 0x%02x)\n", reason);
    g_is_connected = false;
    g_bulk_service.transmission_active = false;
    k_sem_give(&indication_sem);

    if (g_bulk_service.current_conn) {
        bt_conn_unref(g_bulk_service.current_conn);
        g_bulk_service.current_conn = NULL;
    }
}

static void recycled()
{
    printk("Recycled callback\n");
    bluetooth_advertising_start_fast();
}

BT_CONN_CB_DEFINE(conn_callbacks) = {
    .connected = connected,
    .disconnected = disconnected,
    .recycled = recycled
};


int init_ble(uint8_t timer_tick_duration)
{
    int err;
    k_work_queue_init(&retry_work);
    k_work_queue_start(&retry_work, retry_work_stack, K_THREAD_STACK_SIZEOF(retry_work_stack), 4, NULL);
    k_work_init(&work, indication_retry_handler);

    err = initialize_and_mount_fs(&fs_ble, NVS_PARTITION_DEVICE_BLE, NVS_PARTITION_OFFSET_BLE, NVS_PARTITION_SIZE_BLE);
    if (err)
    {
        return 0;
    }

    err = bt_enable(NULL);
    if (IS_ENABLED(CONFIG_SETTINGS)) {
        settings_load();
    }
    bt_gatt_cb_register(&gatt_callbacks);

    g_timer_tick_duration = timer_tick_duration;

    return err;
}

bool is_ble_connected()
{
    return g_is_connected;
};


// =========================================================================
//  SENDING LOGIC
// =========================================================================

static void indicate_cb(struct bt_conn *conn,
                        struct bt_gatt_indicate_params *params,
                        uint8_t err)
{
    if (err != 0U && indication_retry_count < MAX_INDICATION_RETRIES) {
        printk("Indication failed, retry %d/3\n", indication_retry_count + 1);
        indication_retry_count++;
        
        memcpy(&last_ind_params, params, sizeof(struct bt_gatt_indicate_params));
        k_work_submit_to_queue(&retry_work, &work);
    } else {
        if (err == 0U) {
            // printk("Indication success\n"); // Zu viel Spam
            indication_retry_count = 0;
            // Signal success to allow next packet
            k_sem_give(&indication_sem);
        } else {
            printk("Indication failed after %d retries\n", MAX_INDICATION_RETRIES);
            // Auch bei Fehler Semaphore geben, damit es nicht hängt!
            k_sem_give(&indication_sem);
        }
    }
}

int ble_send_start()
{
    if (g_bulk_service.transmission_active != 1)
    {
        return 1;
    }
    struct ble_packet_header header = {
        .flag = TX_FLAG_START,
        .chunk_index = 0,
        .data_size_bytes = g_bulk_service.sdu_size
    };

    int err;
    static uint16_t ram_copy_counter = 0;
    err = read_counter_from_rom(&ram_copy_counter);

    memcpy(tx_buffer, &header, sizeof(header));
    memcpy(tx_buffer + sizeof(header), &g_bulk_service.count, sizeof(g_bulk_service.count));
    memcpy(tx_buffer + sizeof(header) + sizeof(g_bulk_service.count), &ram_copy_counter, sizeof(ram_copy_counter));

    ind_params.attr = &custom_svc.attrs[2]; // Prüfen ob Index stimmt (Drinking Char)
    ind_params.func = indicate_cb;
    ind_params.data = tx_buffer;
    ind_params.len = sizeof(header) + sizeof(g_bulk_service.count) + sizeof(ram_copy_counter);

    k_sem_reset(&indication_sem);

    if (g_bulk_service.current_conn) {
        err = bt_gatt_indicate(g_bulk_service.current_conn, &ind_params);
        if (err) {
            printk("Failed to indicate in send start: %d\n", err);
        }
        return err;
    }
    return -ENOTCONN;
}

bool ble_is_sending()
{
    return g_bulk_service.transmission_active;
}


int ble_prepare_send(uint32_t *data_buffer, const uint32_t num_elements)
{
    if (data_buffer == NULL)
    {
        return 1;
    } else if (num_elements == 0 || num_elements > MAX_TIMESTAMPS)
    {
        return 1;
    };
    
    const uint8_t *bytes = (const uint8_t *)data_buffer;
    memcpy(g_bulk_service.timestamp_bytes, bytes, COUNT_BYTES(num_elements));
    
    /* Debug Print sparsamer machen oder entfernen
    printk("Sending Data:\n");
    for (int i = 0; i < COUNT_BYTES(num_elements); i++) {
        printk("%02X-", bytes[i]);
    }
    printk("\n");
    */

    g_bulk_service.count = num_elements;
    g_bulk_service.transmission_active = true;
    g_bulk_service.idx_to_send = 0;
    return 0;
}

int ble_send_chunk()
{
    // printk("Sending chunk\n"); // Kann Performance kosten

    // 1. Warten
    if (k_sem_take(&indication_sem, K_MSEC(INDICATION_TIMEOUT_MS)) != 0) {
        printk("Previous indication timeout\n");
        return -ETIMEDOUT;
    }
    
    // 2. FIX: Prüfen ob wir überhaupt noch verbunden sind (nach dem Warten)
    if (!g_is_connected || !g_bulk_service.current_conn) {
        printk("Aborting send: Disconnected\n");
        return -ENOTCONN;
    }

    // 3. FIX: Prüfen ob Übertragung noch aktiv (z.B. durch CCC deaktiviert)
    if (g_bulk_service.transmission_active != true) {
        printk("Aborting send: Stopped by User\n");
        return -ECANCELED;
    }

    int err;
    struct ble_packet_header header;
    const uint16_t next_byte_idx = g_bulk_service.idx_to_send;
    uint16_t tx_length = 0;

    if (next_byte_idx < COUNT_BYTES(g_bulk_service.count))
    {
        header.flag = TX_FLAG_DATA;
        header.chunk_index = next_byte_idx / g_bulk_service.sdu_size; 
        header.data_size_bytes = MIN(g_bulk_service.sdu_size, (COUNT_BYTES(g_bulk_service.count) - g_bulk_service.idx_to_send));
        
        // printk("sending index %d\n", header.chunk_index); 
        tx_length = sizeof(header) + header.data_size_bytes;

        if (header.data_size_bytes <= (sizeof(tx_buffer)/sizeof(tx_buffer[0])))
        {
            memcpy(tx_buffer, &header, sizeof(header));
            memcpy(tx_buffer + sizeof(header), &g_bulk_service.timestamp_bytes[next_byte_idx], header.data_size_bytes);
        }

    } else {
        header.flag = TX_FLAG_END;
        header.chunk_index = 0;
        header.data_size_bytes = 0;
        tx_length = sizeof(header);
        memcpy(tx_buffer, &header, sizeof(header));
        g_bulk_service.transmission_active = false; // Ende erreicht
    }
    
    ind_params.attr = &custom_svc.attrs[2];
    ind_params.func = indicate_cb;
    ind_params.data = tx_buffer;
    ind_params.len = tx_length;

    err = bt_gatt_indicate(g_bulk_service.current_conn, &ind_params);
    if (err)
    {
        printk("Failed to indicate in send_chunk: %d\n", err);
        // Semaphor wieder freigeben, da kein Callback kommen wird!
        k_sem_give(&indication_sem);
        return err;
    }
    g_bulk_service.idx_to_send += g_bulk_service.sdu_size;

    return err;
}
