/* VozKey nRF firmware: up to 4 HID keyboard targets driven by the VozKey GATT service.
 * Wire format: docs/protocol.md.
 */
#include <errno.h>
#include <stddef.h>
#include <string.h>

#include <zephyr/bluetooth/bluetooth.h>
#include <zephyr/bluetooth/conn.h>
#include <zephyr/bluetooth/gatt.h>
#include <zephyr/bluetooth/hci.h>
#include <zephyr/bluetooth/services/bas.h>
#include <zephyr/bluetooth/services/hids.h>
#include <zephyr/bluetooth/uuid.h>
#include <zephyr/kernel.h>
#include <zephyr/logging/log.h>
#include <zephyr/settings/settings.h>
#include <zephyr/sys/byteorder.h>
#include <zephyr/usb/class/hid.h>
#include <zephyr/drivers/uart.h>

#include "keymap.h"
#include "mando.h"

void crash_report_boot(void);
#include "targets.h"
#include "text_rx.h"
#include "usb.h"
#include "media.h"
#include "client.h"

LOG_MODULE_REGISTER(vozkey, LOG_LEVEL_INF);

#define VOZKEY_SVC_UUID BT_UUID_128_ENCODE(0x59955853, 0x3d47, 0x4faa, 0xbe9a, 0x2a65ec739a65)
#define REPORT_ID_KBD 0x01U
#define REPORT_ID_MANDO 0x02U
#define REPORT_ID_MEDIA 0x03U
#define KBD_REPORT_LEN 8U
#define KEY_GAP_MS 8

enum cmd_type {
	CMD_TEXT = 0x01,
	CMD_SET_TARGET = 0x02,
	CMD_SET_LAYOUT = 0x03,
	CMD_SET_CHAT_MODE = 0x04,
	CMD_PAIR_NEW = 0x05,
	CMD_FORGET = 0x06,
	CMD_KEY = 0x07,
	CMD_SET_NAME = 0x08,
	CMD_SET_ICON = 0x09,
	CMD_SET_WAKE_ONLY = 0x0A,
	CMD_WAKE = 0x0B,
	CMD_OPEN_PAIRING = 0x0C,
	CMD_KEY_COMBO = 0x0D,
	CMD_HOST_ACTION = 0x0E,
	CMD_MANDO = 0x0F,
	CMD_MEDIA = 0x10,
	CMD_SET_MANDO = 0x11,
};

enum special_key {
	SPECIAL_ENTER = 0x01,
	SPECIAL_BACKSPACE = 0x02,
	SPECIAL_ESCAPE = 0x03,
};

#define COMBO_MAX_STEPS 8
#define ATT_ERR_UNKNOWN_TYPE 0x80
#define ATT_ERR_BAD_VALUE 0x81

/* Keyboard (report 1) and the Mando gamepad (report 2, docs/adr/0001). Bluetooth carries both
 * in one map, or only the keyboard for a host with the Mando off; USB gives each its own
 * interface, because macOS names an interface by its first collection and would never see the
 * Mando behind the keyboard.
 */
#define KBD_MAP \
	0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, /* Generic Desktop, Keyboard, Application */ \
	0x85, REPORT_ID_KBD, \
	0x05, 0x07, 0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01, /* modifiers */ \
	0x75, 0x01, 0x95, 0x08, 0x81, 0x02, \
	0x75, 0x08, 0x95, 0x01, 0x81, 0x03, /* reserved */ \
	0x05, 0x08, 0x19, 0x01, 0x29, 0x05, 0x75, 0x01, 0x95, 0x05, 0x91, 0x02, /* LEDs to Kana */ \
	0x75, 0x03, 0x95, 0x01, 0x91, 0x03, \
	0x05, 0x07, 0x19, 0x00, 0x29, 0x65, 0x15, 0x00, 0x25, 0x65, /* 6 keys */ \
	0x75, 0x08, 0x95, 0x06, 0x81, 0x00, \
	0xC0
#define MANDO_MAP \
	0x05, 0x01, 0x09, 0x05, 0xA1, 0x01, /* Generic Desktop, Game Pad, Application */ \
	0x85, REPORT_ID_MANDO, \
	0x05, 0x09, 0x19, 0x01, 0x29, 0x10, 0x15, 0x00, 0x25, 0x01, /* 16 buttons */ \
	0x75, 0x01, 0x95, 0x10, 0x81, 0x02, \
	0x05, 0x01, 0x09, 0x39, 0x15, 0x00, 0x25, 0x07, 0x35, 0x00, 0x46, 0x3B, 0x01, /* hat, */ \
	0x65, 0x14, 0x75, 0x04, 0x95, 0x01, 0x81, 0x42,                               /* 4 bits */ \
	0x75, 0x04, 0x95, 0x01, 0x81, 0x03,                                           /* padding */ \
	0x65, 0x00, 0x35, 0x00, 0x45, 0x00, /* the axes take no unit or physical range */ \
	0x09, 0x30, 0x09, 0x31, 0x09, 0x32, 0x09, 0x35, 0x09, 0x33, 0x09, 0x34, /* left X Y, triggers Z Rz, right Rx Ry */ \
	0x15, 0x00, 0x26, 0xFF, 0x00, 0x75, 0x08, 0x95, 0x06, 0x81, 0x02, \
	0xC0
/* Media keys (report 3): one Consumer Control usage at a time. On USB it rides the keyboard's
 * interface, after the keyboard collection, so the host still names the interface a keyboard. */
#define MEDIA_MAP \
	0x05, 0x0C, 0x09, 0x01, 0xA1, 0x01, /* Consumer, Consumer Control, Application */ \
	0x85, REPORT_ID_MEDIA, \
	0x15, 0x00, 0x26, 0xFF, 0x03, 0x19, 0x00, 0x2A, 0xFF, 0x03, /* usages 0 to 0x3FF */ \
	0x75, 0x10, 0x95, 0x01, 0x81, 0x00, \
	0xC0
static const uint8_t report_map[] = {KBD_MAP, MANDO_MAP, MEDIA_MAP};
static const uint8_t kbd_map[] = {KBD_MAP, MEDIA_MAP};
static const uint8_t usb_mando_map[] = {MANDO_MAP};


/* ---- Targets: slot table (targets.c), live links per slot, persisted under "vk/t". ---- */

BUILD_ASSERT(sizeof(bt_addr_le_t) == sizeof(struct vk_addr));

#define PAIR_WINDOW_S 60

static void notify_state(void);

static struct targets tg;
static uint8_t last_dropped;
static bool typing;
static struct bt_conn *slot_conn[SLOT_COUNT];
static K_MUTEX_DEFINE(tg_lock);
/* Slots whose host holds the Kana LED on: push-to-talk, status byte 4 bit 4. */
static atomic_t ptt_slots;
/* App in focus on each target, as its desktop client reports it; sent to the phone on change. */
#define FOCUS_MAX 32
static char focus[SLOT_COUNT + 1][FOCUS_MAX]; /* the last one is USB_SLOT */
static uint8_t focus_len[SLOT_COUNT + 1];
static atomic_t focus_dirty;

/* Panel actions for desktop clients: [target, kind, argument], sent on as [kind, argument]. */
#define HOST_ARG_MAX 64
struct host_action {
	uint8_t len;
	uint8_t data[2 + HOST_ARG_MAX];
};
K_MSGQ_DEFINE(host_action_q, sizeof(struct host_action), 4, 1);

/* Client data for the phone (open apps, windows): [seq, payload] chunks relayed as they come,
 * as [slot, seq, payload]. The board never reassembles or reads them. */
#define DATA_CHUNK_MAX 120
struct data_chunk {
	uint8_t len;
	uint8_t data[2 + DATA_CHUNK_MAX];
};
K_MSGQ_DEFINE(data_q, sizeof(struct data_chunk), 8, 1);
static bool queue_host_action(const uint8_t *p, uint16_t len);

static struct vk_addr addr_of(struct bt_conn *conn)
{
	struct vk_addr a;

	memcpy(&a, bt_conn_get_dst(conn), sizeof(a));
	return a;
}

/* One settings key per field ("vk/<slot>/<field>", "vk/active", "vk/ctrl"), so adding a field
 * later never discards the others. A value stored shorter than its field is zero-extended.
 */
struct field {
	const char *name;
	size_t off;
	size_t len;
};

#define SLOT_FIELD(f) {#f, offsetof(struct slot, f), sizeof(((struct slot *)0)->f)}
static const struct field slot_fields[] = {
	SLOT_FIELD(used), SLOT_FIELD(addr), SLOT_FIELD(layout),
	SLOT_FIELD(chat), SLOT_FIELD(name), SLOT_FIELD(icon), SLOT_FIELD(wake_only),
	SLOT_FIELD(mando_off),
};

static void save_fn(struct k_work *w)
{
	char key[24];
	int err = 0;

	k_mutex_lock(&tg_lock, K_FOREVER);
	struct targets copy = tg;
	k_mutex_unlock(&tg_lock);

	uint8_t slots = SLOT_COUNT;

	err |= settings_save_one("vk/slots", &slots, sizeof(slots));
	err |= settings_save_one("vk/active", &copy.active, sizeof(copy.active));
	err |= copy.has_ctrl ? settings_save_one("vk/ctrl", &copy.ctrl, sizeof(copy.ctrl))
			     : settings_delete("vk/ctrl");
	for (int i = 0; i <= USB_SLOT; i++) {
		for (size_t f = 0; f < ARRAY_SIZE(slot_fields); f++) {
			snprintk(key, sizeof(key), "vk/%d/%s", i, slot_fields[f].name);
			err |= settings_save_one(key, (uint8_t *)&copy.s[i] + slot_fields[f].off,
						 slot_fields[f].len);
		}
	}
	if (err != 0) {
		LOG_ERR("saving targets failed");
	}
}
static K_WORK_DEFINE(save_work, save_fn);

static const struct bt_data ad[] = {
	BT_DATA_BYTES(BT_DATA_FLAGS, (BT_LE_AD_GENERAL | BT_LE_AD_NO_BREDR)),
	BT_DATA_BYTES(BT_DATA_UUID16_ALL, BT_UUID_16_ENCODE(BT_UUID_HIDS_VAL),
		      BT_UUID_16_ENCODE(BT_UUID_BAS_VAL)),
	BT_DATA_BYTES(BT_DATA_GAP_APPEARANCE, (CONFIG_BT_DEVICE_APPEARANCE & 0xffU),
		      (CONFIG_BT_DEVICE_APPEARANCE >> 8)),
	/* In the advertisement itself: Windows lists devices without an active scan. */
	BT_DATA(BT_DATA_NAME_COMPLETE, CONFIG_BT_DEVICE_NAME, sizeof(CONFIG_BT_DEVICE_NAME) - 1),
};

static const struct bt_data sd[] = {
	BT_DATA(BT_DATA_NAME_COMPLETE, CONFIG_BT_DEVICE_NAME, sizeof(CONFIG_BT_DEVICE_NAME) - 1),
};

/* ---- Board mode: pairing, active, sleep, and who may connect (docs/protocol.md). ---- */

#define IDLE_SLEEP_S (10 * 60)
#define WAKE_WINDOW_S 15
#define SLOW_ADV_INTERVAL 1600 /* 1 s in 0.625 ms units */

/* Times in k_uptime_get() ms, guarded by tg_lock. */
static int64_t pairing_until_ms = PAIR_WINDOW_S * MSEC_PER_SEC;
static int64_t last_activity_ms;
static int64_t wake_until_ms[SLOT_COUNT];

struct mode {
	bool pairing;
	bool sleeping;
	uint8_t waking; /* bit i: slot i is being woken */
};

/* Caller holds tg_lock. Pairing stays open until a control phone exists. */
static struct mode mode_now(void)
{
	int64_t now = k_uptime_get();
	struct mode m = {
		.pairing = !tg.has_ctrl || now < pairing_until_ms,
		.sleeping = now - last_activity_ms >= IDLE_SLEEP_S * MSEC_PER_SEC,
	};

	for (int i = 0; i < SLOT_COUNT; i++) {
		m.waking |= now < wake_until_ms[i] ? BIT(i) : 0;
	}
	return m;
}

/* Two identities (docs/protocol.md, "Identidades"). The control phone bonds to CTRL_ID, whose
 * address no target knows, so its advertising never wakes a sleeping host. Targets bond to
 * KBD_ID, which advertises open to all in pairing mode and otherwise to one host through the
 * filter accept list. Not directed: hosts with private addresses (Android, the Quest) never
 * answered directed advertising.
 */
#define KBD_ID BT_ID_DEFAULT
#define CTRL_ID 1
#define TURN_S 5 /* several hosts to reconnect: each gets the directed advertising this long */

/* Not discoverable: computers list only discoverable devices, so they pair with the keyboard
 * identity only. The phone finds the board by its service UUID. */
static const struct bt_data ctrl_ad[] = {
	BT_DATA_BYTES(BT_DATA_FLAGS, BT_LE_AD_NO_BREDR),
	BT_DATA_BYTES(BT_DATA_UUID128_ALL, VOZKEY_SVC_UUID),
};

static struct bt_le_ext_adv *ctrl_adv, *kbd_adv;
static struct bt_le_adv_param ctrl_param, kbd_param;
static bt_addr_le_t kbd_peer;
static bool kbd_on;

static bool on_ctrl_id(struct bt_conn *conn)
{
	struct bt_conn_info info;

	return bt_conn_get_info(conn, &info) == 0 && info.id == CTRL_ID;
}

static void start_set(struct bt_le_ext_adv *set)
{
	int err = bt_le_ext_adv_start(set, BT_LE_EXT_ADV_START_DEFAULT);

	/* -EALREADY: running. -ENOMEM: every connection slot is in use. */
	if (err != 0 && err != -EALREADY && err != -ENOMEM) {
		LOG_ERR("advertising failed (%d)", err);
	}
}

/* Restarts the sets with their current parameters. Never stops one: stopping frees a
 * connection object, whose recycled callback calls this.
 */
static void resume_advertising(void)
{
	if (ctrl_adv) {
		start_set(ctrl_adv);
	}
	if (kbd_adv && kbd_on) {
		start_set(kbd_adv);
	}
}

static void resume_fn(struct k_work *w)
{
	resume_advertising();
}
static K_WORK_DEFINE(resume_work, resume_fn);

static int reconnect_slot(struct mode m)
{
	uint16_t connected = 0;

	k_mutex_lock(&tg_lock, K_FOREVER);
	for (int i = 0; i < SLOT_COUNT; i++) {
		connected |= slot_conn[i] ? BIT(i) : 0;
	}
	int slot = targets_reconnect_slot(&tg, m.sleeping, m.waking, connected,
					  k_uptime_get() / (TURN_S * MSEC_PER_SEC));
	if (slot != NO_SLOT) {
		memcpy(&kbd_peer, &tg.s[slot].addr, sizeof(kbd_peer));
	}
	k_mutex_unlock(&tg_lock);
	return slot;
}

static void apply_advertising(struct mode m, int slot)
{
	bool slow = m.sleeping && !m.pairing;
	uint32_t ctrl_opt = BT_LE_ADV_OPT_CONN;

	bt_le_ext_adv_stop(ctrl_adv);
	bt_le_ext_adv_stop(kbd_adv);
	bt_le_filter_accept_list_clear();
	k_mutex_lock(&tg_lock, K_FOREVER);
	if (!m.pairing && tg.has_ctrl) {
		bt_le_filter_accept_list_add((const bt_addr_le_t *)&tg.ctrl);
		ctrl_opt |= BT_LE_ADV_OPT_FILTER_CONN;
	}
	if (!m.pairing && slot != NO_SLOT) {
		/* One list for both sets: the phone could reach the keyboard set and the host the
		 * control set, but neither knows the other identity's address. */
		bt_le_filter_accept_list_add(&kbd_peer);
	}
	k_mutex_unlock(&tg_lock);

	ctrl_param = (struct bt_le_adv_param)BT_LE_ADV_PARAM_INIT(
		ctrl_opt, slow ? SLOW_ADV_INTERVAL : BT_GAP_ADV_FAST_INT_MIN_2,
		slow ? SLOW_ADV_INTERVAL : BT_GAP_ADV_FAST_INT_MAX_2, NULL);
	ctrl_param.id = CTRL_ID;
	bt_le_ext_adv_update_param(ctrl_adv, &ctrl_param);

	kbd_on = m.pairing || slot != NO_SLOT;
	if (m.pairing) {
		kbd_param = (struct bt_le_adv_param)BT_LE_ADV_PARAM_INIT(
			BT_LE_ADV_OPT_CONN, BT_GAP_ADV_FAST_INT_MIN_2, BT_GAP_ADV_FAST_INT_MAX_2, NULL);
	} else if (slot != NO_SLOT) {
		kbd_param = (struct bt_le_adv_param)BT_LE_ADV_PARAM_INIT(
			BT_LE_ADV_OPT_CONN | BT_LE_ADV_OPT_FILTER_CONN, BT_GAP_ADV_FAST_INT_MIN_2,
			BT_GAP_ADV_FAST_INT_MAX_2, NULL);
	}
	if (kbd_on) {
		kbd_param.id = KBD_ID;
		int err = bt_le_ext_adv_update_param(kbd_adv, &kbd_param);
		if (err == 0 && m.pairing) {
			err = bt_le_ext_adv_set_data(kbd_adv, ad, ARRAY_SIZE(ad), sd, ARRAY_SIZE(sd));
		} else if (err == 0) {
			err = bt_le_ext_adv_set_data(kbd_adv, NULL, 0, NULL, 0);
		}
		if (err != 0) {
			LOG_ERR("keyboard advertising setup failed (%d)", err);
		}
	}
	resume_advertising();
	LOG_INF("mode %s%s, waking 0x%x, keyboard adv %s %d", m.pairing ? "pairing" : "closed",
		m.sleeping ? " sleeping" : "", m.waking,
		m.pairing ? "open" : (slot != NO_SLOT ? "to slot" : "off"), slot);
}

static struct mode applied;
static int applied_slot = NO_SLOT;
static atomic_t adv_dirty = ATOMIC_INIT(1);

/* Once a second: expire windows, enter sleep, re-advertise when the mode changed. */
static void mode_tick_fn(struct k_work *w);
static K_WORK_DELAYABLE_DEFINE(mode_tick, mode_tick_fn);

static void mode_tick_fn(struct k_work *w)
{
	k_mutex_lock(&tg_lock, K_FOREVER);
	struct mode m = mode_now();
	if (!m.pairing && tg.pair_slot != NO_SLOT) {
		LOG_INF("pairing window for slot %d closed", tg.pair_slot);
		tg.pair_slot = NO_SLOT;
	}
	k_mutex_unlock(&tg_lock);

	bool changed = m.pairing != applied.pairing || m.sleeping != applied.sleeping ||
		       m.waking != applied.waking;
	int slot = m.pairing ? NO_SLOT : reconnect_slot(m);
	if (atomic_clear(&adv_dirty) || changed || slot != applied_slot) {
		apply_advertising(m, slot);
		applied = m;
		applied_slot = slot;
	}
	if (changed || m.pairing) {
		notify_state(); /* pairing: the countdown in status byte 7 */
	}
	k_work_reschedule(&mode_tick, K_SECONDS(1));
}

/* Re-evaluate now, and re-advertise even if the mode did not change (after a connection). */
static void mode_kick(void)
{
	atomic_set(&adv_dirty, 1);
	k_work_reschedule(&mode_tick, K_NO_WAIT);
}

/* Caller holds tg_lock. */
static void open_pairing_locked(void)
{
	pairing_until_ms = k_uptime_get() + PAIR_WINDOW_S * MSEC_PER_SEC;
}

static uint32_t uptime_s(void)
{
	return (uint32_t)(k_uptime_get() / MSEC_PER_SEC);
}

static void wake_slot(int slot)
{
	k_mutex_lock(&tg_lock, K_FOREVER);
	wake_until_ms[slot] = k_uptime_get() + WAKE_WINDOW_S * MSEC_PER_SEC;
	targets_touch(&tg, slot, uptime_s());
	k_mutex_unlock(&tg_lock);
	LOG_INF("waking slot %d", slot);
	mode_kick();
}

static enum bt_security_err pairing_accept(struct bt_conn *conn,
					   const struct bt_conn_pairing_feat *feat)
{
	k_mutex_lock(&tg_lock, K_FOREVER);
	bool open = mode_now().pairing;
	k_mutex_unlock(&tg_lock);
	if (!open) {
		LOG_WRN("pairing from %s refused: pairing mode closed", bt_conn_dst_str(conn));
		return BT_SECURITY_ERR_PAIR_NOT_ALLOWED;
	}
	return BT_SECURITY_ERR_SUCCESS;
}

static struct bt_conn_auth_cb auth_cb = {
	.pairing_accept = pairing_accept,
};

static int read_into(void *dst, size_t cap, size_t len, settings_read_cb read, void *arg)
{
	memset(dst, 0, cap);
	return read(arg, dst, MIN(len, cap)) < 0 ? -EIO : 0;
}

/* How many Bluetooth slots the stored table was written with; 0 before "vk/slots" existed,
 * when there were 4 and USB kept its settings as slot 4. */
static uint8_t stored_slots;

static int targets_settings_set(const char *name, size_t len, settings_read_cb read, void *arg)
{
	const char *rest;

	if (settings_name_steq(name, "slots", NULL)) {
		return read_into(&stored_slots, sizeof(stored_slots), len, read, arg);
	}
	if (settings_name_steq(name, "active", NULL)) {
		return read_into(&tg.active, sizeof(tg.active), len, read, arg);
	}
	if (settings_name_steq(name, "ctrl", NULL)) {
		tg.has_ctrl = true;
		return read_into(&tg.ctrl, sizeof(tg.ctrl), len, read, arg);
	}
	int slot = name[0] - '0';
	if (slot < 0 || slot > USB_SLOT || name[1] != '/') {
		return -ENOENT;
	}
	rest = &name[2];
	for (size_t f = 0; f < ARRAY_SIZE(slot_fields); f++) {
		if (settings_name_steq(rest, slot_fields[f].name, NULL)) {
			return read_into((uint8_t *)&tg.s[slot] + slot_fields[f].off,
					 slot_fields[f].len, len, read, arg);
		}
	}
	return -ENOENT;
}
/* A table from the 4-slot firmware: USB's settings sit in Bluetooth slot 4; move them. */
static int targets_settings_commit(void)
{
	if (stored_slots == SLOT_COUNT) {
		return 0;
	}
	k_mutex_lock(&tg_lock, K_FOREVER);
	struct slot *old = &tg.s[4], *usb = &tg.s[USB_SLOT];

	usb->layout = old->layout;
	usb->chat = old->chat;
	memcpy(usb->icon, old->icon, ICON_LEN);
	memcpy(usb->name, old->name, NAME_LEN);
	memset(old, 0, sizeof(*old));
	old->layout = 1; /* ES, the protocol default */
	k_mutex_unlock(&tg_lock);
	LOG_INF("targets moved from %u to %u slots", stored_slots ? stored_slots : 4, SLOT_COUNT);
	k_work_submit(&save_work);
	return 0;
}
SETTINGS_STATIC_HANDLER_DEFINE(vk, "vk", NULL, targets_settings_set, targets_settings_commit, NULL);

/* Drops a slot's host: removes the bond (which disconnects it) and frees the slot. */
static void forget_slot(int slot)
{
	k_mutex_lock(&tg_lock, K_FOREVER);
	bool used = tg.s[slot].used;
	bt_addr_le_t addr;
	memcpy(&addr, &tg.s[slot].addr, sizeof(addr));
	targets_clear_slot(&tg, slot);
	k_mutex_unlock(&tg_lock);
	if (used) {
		bt_unpair(BT_ID_DEFAULT, &addr);
	}
}

/* ---- Mando: the latest report goes to one slot; silence for MANDO_HOLD_MS releases it. ---- */

#define MANDO_HOLD_MS 500

static struct {
	struct k_spinlock lock;
	uint8_t slot;
	uint8_t report[MANDO_REPORT_LEN];
	bool held;
} mando;

static void mando_send(uint8_t slot, const uint8_t report[MANDO_REPORT_LEN])
{
	if (slot == TARGET_USB) {
		int err = vk_usb_send(REPORT_ID_MANDO, report, MANDO_REPORT_LEN);
		if (err != 0 && err != -ENOTCONN) {
			LOG_WRN("mando to USB failed (%d)", err);
		}
		return;
	}
	k_mutex_lock(&tg_lock, K_FOREVER);
	struct bt_conn *conn = slot_conn[slot] && !tg.s[slot].mando_off ? bt_conn_ref(slot_conn[slot])
									 : NULL;
	k_mutex_unlock(&tg_lock);
	if (!conn) {
		return;
	}
	int err = bt_hids_report_send(conn, REPORT_ID_MANDO, report, MANDO_REPORT_LEN, NULL, NULL);
	if (err != 0 && err != -ENOTCONN && err != -EINVAL) {
		LOG_WRN("mando to slot %u failed (%d)", slot, err);
	}
	bt_conn_unref(conn);
}

static void mando_fn(struct k_work *w)
{
	uint8_t report[MANDO_REPORT_LEN];
	k_spinlock_key_t key = k_spin_lock(&mando.lock);
	uint8_t slot = mando.slot;
	memcpy(report, mando.report, sizeof(report));
	k_spin_unlock(&mando.lock, key);
	mando_send(slot, report);
}
static K_WORK_DEFINE(mando_work, mando_fn);

static void mando_release_fn(struct k_work *w)
{
	k_spinlock_key_t key = k_spin_lock(&mando.lock);
	bool was_held = mando.held;
	mando.held = false;
	mando_neutral(mando.report);
	k_spin_unlock(&mando.lock, key);
	if (was_held) {
		LOG_INF("mando released");
		k_work_submit(&mando_work);
	}
}
static K_WORK_DELAYABLE_DEFINE(mando_release, mando_release_fn);

static void mando_set(uint8_t slot, const uint8_t report[MANDO_REPORT_LEN])
{
	uint8_t neutral[MANDO_REPORT_LEN];

	mando_neutral(neutral);
	k_spinlock_key_t key = k_spin_lock(&mando.lock);
	uint8_t old = mando.slot;
	bool moved = mando.held && old != slot;
	mando.slot = slot;
	memcpy(mando.report, report, MANDO_REPORT_LEN);
	mando.held = memcmp(report, neutral, MANDO_REPORT_LEN) != 0;
	k_spin_unlock(&mando.lock, key);
	if (moved) {
		mando_send(old, neutral); /* runs on BT RX; the old slot must not keep a button down */
	}
	k_work_submit(&mando_work);
	k_work_reschedule(&mando_release, K_MSEC(MANDO_HOLD_MS));
}

/* ---- Per-host report map: a host with the Mando off reads the map without it. ----
 *
 * Hosts keep the map they read (BlueZ caches it with the GATT database), so after a change the
 * host gets Service Changed for the HID service and reads it again. A slot changed while it is
 * away gets it when it reconnects.
 */

static const struct bt_gatt_attr *sc_attr;
static atomic_t map_dirty; /* bit i: slot i holds a stale map */
static atomic_t sc_busy;   /* bit i: slot i has an indication in flight */
static struct bt_gatt_indicate_params sc_params[SLOT_COUNT];
static uint8_t sc_range[SLOT_COUNT][4];

static ssize_t read_report_map(struct bt_conn *conn, const struct bt_gatt_attr *attr, void *buf,
			       uint16_t len, uint16_t offset)
{
	bool off = false;

	k_mutex_lock(&tg_lock, K_FOREVER);
	for (int i = 0; i < SLOT_COUNT; i++) {
		if (slot_conn[i] == conn) {
			off = tg.s[i].mando_off;
		}
	}
	k_mutex_unlock(&tg_lock);
	if (offset == 0) {
		LOG_INF("%s reads the report map %s the Mando", bt_conn_dst_str(conn),
			off ? "without" : "with");
	}
	return off ? bt_gatt_attr_read(conn, attr, buf, len, offset, kbd_map, sizeof(kbd_map))
		   : bt_gatt_attr_read(conn, attr, buf, len, offset, report_map, sizeof(report_map));
}

struct hids_range {
	uint16_t start, end;
};

static uint8_t find_hids_range(const struct bt_gatt_attr *attr, uint16_t handle, void *user_data)
{
	struct hids_range *r = user_data;

	if (bt_uuid_cmp(attr->uuid, BT_UUID_GATT_PRIMARY) != 0 &&
	    bt_uuid_cmp(attr->uuid, BT_UUID_GATT_SECONDARY) != 0) {
		return BT_GATT_ITER_CONTINUE;
	}
	if (r->start != 0) {
		r->end = handle - 1;
		return BT_GATT_ITER_STOP;
	}
	if (bt_uuid_cmp(attr->user_data, BT_UUID_HIDS) == 0) {
		r->start = handle;
	}
	return BT_GATT_ITER_CONTINUE;
}

static struct k_work map_work;

static void sc_done(struct bt_conn *conn, struct bt_gatt_indicate_params *params, uint8_t err)
{
	int slot = params - sc_params;

	if (err != 0) {
		LOG_WRN("slot %d did not confirm Service Changed (0x%02x)", slot, err);
		atomic_or(&map_dirty, BIT(slot));
	} else {
		LOG_INF("slot %d confirmed Service Changed", slot);
	}
}

static void sc_destroy(struct bt_gatt_indicate_params *params)
{
	atomic_and(&sc_busy, ~BIT(params - sc_params));
	k_work_submit(&map_work); /* a change that came while this one was in flight */
}

static void map_fn(struct k_work *w)
{
	struct hids_range r = {0, 0xFFFF};

	bt_gatt_foreach_attr(0x0001, 0xFFFF, find_hids_range, &r);
	for (int i = 0; i < SLOT_COUNT; i++) {
		if (!(atomic_get(&map_dirty) & BIT(i)) || (atomic_get(&sc_busy) & BIT(i))) {
			continue;
		}
		k_mutex_lock(&tg_lock, K_FOREVER);
		struct bt_conn *conn = slot_conn[i] ? bt_conn_ref(slot_conn[i]) : NULL;
		k_mutex_unlock(&tg_lock);
		if (!conn) {
			continue; /* stays dirty until the host reconnects */
		}
		atomic_and(&map_dirty, ~BIT(i));
		if (!bt_gatt_is_subscribed(conn, sc_attr, BT_GATT_CCC_INDICATE)) {
			LOG_WRN("slot %d is not subscribed to Service Changed: it keeps its report map "
				"until it pairs again",
				i);
			bt_conn_unref(conn);
			continue;
		}
		sys_put_le16(r.start, &sc_range[i][0]);
		sys_put_le16(r.end, &sc_range[i][2]);
		sc_params[i] = (struct bt_gatt_indicate_params){
			.attr = sc_attr,
			.func = sc_done,
			.destroy = sc_destroy,
			.data = sc_range[i],
			.len = sizeof(sc_range[i]),
		};
		atomic_or(&sc_busy, BIT(i));
		int err = bt_gatt_indicate(conn, &sc_params[i]);
		if (err != 0) {
			LOG_WRN("Service Changed to slot %d failed (%d)", i, err);
			atomic_and(&sc_busy, ~BIT(i));
			atomic_or(&map_dirty, BIT(i));
		} else {
			LOG_INF("Service Changed 0x%04x-0x%04x to slot %d", r.start, r.end, i);
		}
		bt_conn_unref(conn);
	}
}

/* Serves the report map per host. Call after bt_hids_register(). */
static int report_map_per_host_init(void)
{
	struct bt_gatt_attr *map = bt_gatt_find_by_uuid(NULL, 0, BT_UUID_HIDS_REPORT_MAP);

	sc_attr = bt_gatt_find_by_uuid(NULL, 0, BT_UUID_GATT_SC);
	if (!map || !sc_attr) {
		return -ENOENT;
	}
	map->read = read_report_map; /* the HID service's handler serves one map to every host */
	k_work_init(&map_work, map_fn);
	return 0;
}

/* ---- Typing queue: GATT callbacks enqueue, one worker types to each chosen target. ---- */

struct typing_job {
	uint16_t len;
	uint8_t data[TEXT_RX_MAX];
	bool is_key;
	bool is_combo; /* data[0] slot or TARGET_BROADCAST, then (modifiers, HID key) per step */
	bool is_media; /* data[0] slot or TARGET_BROADCAST, then the usage, little-endian */
};

K_MSGQ_DEFINE(typing_q, sizeof(struct typing_job), 2, 4);
static struct text_rx rx;

/* A target's link: its Bluetooth connection, or NULL for the USB target. A macro, because
 * bt_conn_dst_str() is a temporary that must live in the caller's log statement.
 */
#define link_name(conn) ((conn) ? bt_conn_dst_str(conn) : "USB")

static int send_hid(struct bt_conn *conn, uint8_t id, const uint8_t *report, size_t len)
{
	return conn ? bt_hids_report_send(conn, id, report, len, NULL, NULL)
		    : vk_usb_send(id, report, len);
}

/* Full TX buffers would drop a key: a lost press loses a character, a lost release leaves the
 * key down and the host repeats it ("teneeeee"). Wait and try again, at most ~200 ms. */
static void send_report(struct bt_conn *conn, uint8_t mod, uint8_t key)
{
	uint8_t report[KBD_REPORT_LEN] = {mod, 0, key};
	int err;

	for (int i = 0; i < 20; i++) {
		err = send_hid(conn, REPORT_ID_KBD, report, KBD_REPORT_LEN);
		if (err != -ENOMEM && err != -ENOBUFS && err != -EAGAIN && err != -EBUSY) {
			break;
		}
		k_msleep(10);
	}
	if (err != 0 && err != -ENOTCONN && err != -EINVAL) {
		LOG_WRN("report to %s failed (%d)", link_name(conn), err);
	}
	k_msleep(KEY_GAP_MS);
}

static void tap(struct bt_conn *conn, uint8_t mod, uint8_t key)
{
	send_report(conn, mod, key);
	send_report(conn, 0, 0);
}

static void type_text(struct bt_conn *conn, enum layout layout, const uint8_t *s, size_t len)
{
	unsigned substituted = 0, dropped = 0;

	while (len > 0) {
		uint32_t cp;
		size_t used = utf8_next(s, len, &cp);
		struct key_seq seq;
		enum map_result res = keymap_map(layout, cp, &seq);

		substituted += res == MAP_SUBSTITUTED;
		dropped += res == MAP_DROPPED;
		for (int i = 0; i < seq.n; i++) {
			tap(conn, seq.k[i].mod, seq.k[i].key);
		}
		s += used;
		len -= used;
	}
	last_dropped = MAX(last_dropped, MIN(dropped, 255U));
	LOG_INF("typed to %s, substituted %u, dropped %u", link_name(conn), substituted, dropped);
}

/* Chat mode wraps each message in Enter so games open the chat box, then send it. */
#define CHAT_OPEN_MS 60

static void deliver(struct bt_conn *conn, const struct slot *slot, const struct typing_job *job)
{
	static const uint8_t special[] = {
		[SPECIAL_ENTER] = HID_KEY_ENTER,
		[SPECIAL_BACKSPACE] = HID_KEY_BACKSPACE,
		[SPECIAL_ESCAPE] = HID_KEY_ESC,
	};

	if (job->is_key) {
		tap(conn, 0, special[job->data[0]]);
		return;
	}
	if (job->is_media) {
		uint8_t report[MEDIA_REPORT_LEN];

		media_report((uint16_t)(job->data[1] | (job->data[2] << 8)), report);
		send_hid(conn, REPORT_ID_MEDIA, report, MEDIA_REPORT_LEN);
		k_msleep(KEY_GAP_MS);
		media_report(0, report);
		send_hid(conn, REPORT_ID_MEDIA, report, MEDIA_REPORT_LEN);
		k_msleep(KEY_GAP_MS);
		return;
	}
	if (job->is_combo) {
		for (size_t i = 1; i + 1 < job->len; i += 2) {
			tap(conn, job->data[i], job->data[i + 1]);
		}
		return;
	}
	if (slot->chat) {
		tap(conn, 0, HID_KEY_ENTER);
		k_msleep(CHAT_OPEN_MS);
	}
	type_text(conn, (enum layout)slot->layout, job->data, job->len);
	if (slot->chat) {
		tap(conn, 0, HID_KEY_ENTER);
	}
}

/* A single active target that is paired but disconnected is woken, and typing waits for it.
 * Broadcast never wakes anyone.
 */
static void wake_active_target(void)
{
	k_mutex_lock(&tg_lock, K_FOREVER);
	int slot = tg.active;
	bool asleep = slot < SLOT_COUNT && tg.s[slot].used && slot_conn[slot] == NULL;
	k_mutex_unlock(&tg_lock);
	if (slot == TARGET_USB && vk_usb_mounted() && !vk_usb_ready()) {
		LOG_INF("waking USB host");
		if (vk_usb_wake(WAKE_WINDOW_S * MSEC_PER_SEC)) {
			k_msleep(500); /* let the host re-enable input reports */
		} else {
			LOG_WRN("USB host did not wake");
		}
		return;
	}
	if (!asleep) {
		return;
	}
	wake_slot(slot);
	for (int t = 0; t < WAKE_WINDOW_S * 10; t++) {
		k_msleep(100);
		k_mutex_lock(&tg_lock, K_FOREVER);
		bool up = slot_conn[slot] != NULL;
		k_mutex_unlock(&tg_lock);
		if (up) {
			k_msleep(500); /* let the host re-enable input reports */
			return;
		}
	}
	LOG_WRN("slot %d did not wake", slot);
}

/* Broadcast types the message to each target in turn; layouts may differ per target. */
static void typing_thread(void *a, void *b, void *c)
{
	static struct typing_job job;

	for (;;) {
		struct bt_conn *conns[SLOT_COUNT + 1]; /* NULL: the USB target */
		struct slot slots[SLOT_COUNT + 1];
		int n = 0;

		k_msgq_get(&typing_q, &job, K_FOREVER);
		bool targeted = (job.is_combo || job.is_media) && job.data[0] != TARGET_BROADCAST;

		if (!targeted) {
			wake_active_target();
		}
		k_mutex_lock(&tg_lock, K_FOREVER);
		for (int i = 0; i <= USB_SLOT; i++) {
			bool wanted = targeted ? targets_index(job.data[0]) == i : targets_slot_gets_keys(&tg, i);
			bool up = i == USB_SLOT ? vk_usb_mounted() : slot_conn[i] != NULL;

			if (up && wanted) {
				conns[n] = i == USB_SLOT ? NULL : bt_conn_ref(slot_conn[i]);
				slots[n++] = tg.s[i];
			}
		}
		k_mutex_unlock(&tg_lock);
		typing = true;
		last_dropped = 0;
		notify_state();
		if (n == 0) {
			LOG_WRN("no connected target for active %u", tg.active);
		}
		for (int i = 0; i < n; i++) {
			deliver(conns[i], &slots[i], &job);
			if (conns[i]) {
				bt_conn_unref(conns[i]);
			}
		}
		typing = false;
		notify_state();
	}
}
K_THREAD_DEFINE(typing_tid, 2048, typing_thread, NULL, NULL, NULL, 7, 0, 0);

/* ---- VozKey GATT service ---- */

#define VOZKEY_CMD_UUID BT_UUID_128_ENCODE(0xa2ec7296, 0xfa78, 0x4d1e, 0xb0b2, 0xe9dc195b54c2)

static struct bt_uuid_128 vozkey_svc = BT_UUID_INIT_128(VOZKEY_SVC_UUID);
static struct bt_uuid_128 vozkey_cmd = BT_UUID_INIT_128(VOZKEY_CMD_UUID);
static struct bt_uuid_128 vozkey_status = BT_UUID_INIT_128(
	BT_UUID_128_ENCODE(0x445de425, 0xe025, 0x4476, 0x811a, 0x4d4d3c65c04c));
static struct bt_uuid_128 vozkey_targets = BT_UUID_INIT_128(
	BT_UUID_128_ENCODE(0x7c12b60e, 0x01bf, 0x45d0, 0x965f, 0x1eabf6947bc7));

#define PROTOCOL_VERSION 3
#define STATUS_LEN 8

/* The live control link; status and targets notify only here. */
static struct bt_conn *control_conn;

/* Returns false when another phone owns control and pairing mode is closed. Any use of the
 * service by the control phone counts as activity and ends sleep.
 */
/* `may_claim`: during pairing an unknown phone may take control. Only the app's own reads and
 * writes claim it; a computer that merely pairs with the control identity must not. */
static bool mark_control_as(struct bt_conn *conn, bool may_claim)
{
	if (!on_ctrl_id(conn)) {
		return false; /* targets reach the keyboard identity only */
	}
	struct vk_addr a = addr_of(conn);
	k_mutex_lock(&tg_lock, K_FOREVER);
	bool claim_open = may_claim && mode_now().pairing;
	bool known = tg.has_ctrl && memcmp(&tg.ctrl, &a, sizeof(a)) == 0;
	if (!known && tg.has_ctrl && !claim_open) {
		k_mutex_unlock(&tg_lock);
		return false;
	}
	bool was_sleeping = mode_now().sleeping;
	last_activity_ms = k_uptime_get();
	if (!known) {
		int slot = targets_find(&tg, &a);
		if (slot != NO_SLOT && slot_conn[slot] == conn) {
			bt_conn_unref(slot_conn[slot]);
			slot_conn[slot] = NULL;
		}
		targets_set_control(&tg, &a);
	}
	bool new_link = control_conn != conn;
	if (new_link) {
		if (control_conn) {
			bt_conn_unref(control_conn);
		}
		control_conn = bt_conn_ref(conn);
	}
	k_mutex_unlock(&tg_lock);
	if (!known) {
		LOG_INF("control link: %s", bt_conn_dst_str(conn));
		k_work_submit(&save_work);
	}
	if (new_link) {
		notify_state();
	}
	if (was_sleeping) {
		mode_kick();
	}
	return true;
}

static bool mark_control(struct bt_conn *conn)
{
	return mark_control_as(conn, true);
}

static bool valid_slot(uint8_t s)
{
	return s < SLOT_COUNT;
}

static ssize_t write_cmd(struct bt_conn *conn, const struct bt_gatt_attr *attr, const void *buf,
			 uint16_t len, uint16_t offset, uint8_t flags)
{
	const uint8_t *p = buf;
	static struct typing_job job;

	if (offset != 0 || len < 1) {
		return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
	}
	if (!mark_control(conn)) {
		LOG_WRN("command from %s refused: not the control phone", bt_conn_dst_str(conn));
		return BT_GATT_ERR(BT_ATT_ERR_WRITE_NOT_PERMITTED);
	}

	switch (p[0]) {
	case CMD_TEXT:
		if (len < 2) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		if (text_rx_push(&rx, p[1], &p[2], len - 2) == TEXT_RX_COMPLETE) {
			job.is_key = false;
			job.is_combo = false;
			job.is_media = false;
			job.len = rx.len;
			memcpy(job.data, rx.buf, rx.len);
			if (k_msgq_put(&typing_q, &job, K_NO_WAIT) != 0) {
				LOG_WRN("typing queue full, message dropped");
			}
		}
		return len;
	case CMD_SET_TARGET:
		if (len != 2 || !(targets_index(p[1]) != NO_SLOT || p[1] == TARGET_BROADCAST)) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		k_mutex_lock(&tg_lock, K_FOREVER);
		tg.active = p[1];
		int idx = targets_index(p[1]);
		bool asleep = idx != NO_SLOT && idx < SLOT_COUNT && tg.s[idx].used && !slot_conn[idx];
		targets_touch(&tg, idx, uptime_s());
		k_mutex_unlock(&tg_lock);
		LOG_INF("active target 0x%02x", p[1]);
		if (asleep) {
			wake_slot(idx); /* a sleeping host comes back as soon as it is chosen */
		}
		k_work_submit(&save_work);
		notify_state();
		return len;
	case CMD_SET_LAYOUT:
	case CMD_SET_CHAT_MODE:
		if (len != 3 || targets_index(p[1]) == NO_SLOT ||
		    p[2] > (p[0] == CMD_SET_LAYOUT ? LAYOUT_US_MAC : 1)) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		k_mutex_lock(&tg_lock, K_FOREVER);
		if (p[0] == CMD_SET_LAYOUT) {
			tg.s[targets_index(p[1])].layout = p[2];
		} else {
			tg.s[targets_index(p[1])].chat = p[2];
		}
		k_mutex_unlock(&tg_lock);
		k_work_submit(&save_work);
		notify_state();
		return len;
	case CMD_PAIR_NEW:
		if (len != 2 || !valid_slot(p[1])) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		forget_slot(p[1]);
		k_mutex_lock(&tg_lock, K_FOREVER);
		tg.pair_slot = p[1];
		open_pairing_locked();
		k_mutex_unlock(&tg_lock);
		mode_kick();
		LOG_INF("pairing window open for slot %u", p[1]);
		k_work_submit(&save_work);
		notify_state();
		return len;
	case CMD_FORGET:
		if (len != 2 || !valid_slot(p[1])) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		forget_slot(p[1]);
		LOG_INF("slot %u forgotten", p[1]);
		k_work_submit(&save_work);
		notify_state();
		return len;
	case CMD_SET_NAME:
	case CMD_SET_ICON: {
		bool is_name = p[0] == CMD_SET_NAME;
		size_t max = is_name ? NAME_LEN : ICON_LEN;

		if (len < 2 || targets_index(p[1]) == NO_SLOT || len - 2 > max) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		k_mutex_lock(&tg_lock, K_FOREVER);
		int idx = targets_index(p[1]);
		uint8_t *dst = is_name ? tg.s[idx].name : tg.s[idx].icon;
		memset(dst, 0, max);
		memcpy(dst, &p[2], len - 2);
		k_mutex_unlock(&tg_lock);
		k_work_submit(&save_work);
		notify_state();
		return len;
	}
	case CMD_SET_MANDO: {
		if (len != 3 || !valid_slot(p[1]) || p[2] > 1) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		k_mutex_lock(&tg_lock, K_FOREVER);
		bool changed = tg.s[p[1]].mando_off != !p[2];
		tg.s[p[1]].mando_off = !p[2];
		k_mutex_unlock(&tg_lock);
		if (changed) {
			LOG_INF("slot %u Mando %s", p[1], p[2] ? "on" : "off");
			atomic_or(&map_dirty, BIT(p[1]));
			k_work_submit(&map_work);
			k_work_submit(&save_work);
			notify_state();
		}
		return len;
	}
	case CMD_SET_WAKE_ONLY:
		if (len != 3 || !valid_slot(p[1]) || p[2] > 1) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		k_mutex_lock(&tg_lock, K_FOREVER);
		tg.s[p[1]].wake_only = p[2];
		k_mutex_unlock(&tg_lock);
		k_work_submit(&save_work);
		mode_kick();
		notify_state();
		return len;
	case CMD_WAKE:
		if (len != 2 || !valid_slot(p[1])) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		wake_slot(p[1]);
		return len;
	case CMD_OPEN_PAIRING:
		if (len != 1) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		k_mutex_lock(&tg_lock, K_FOREVER);
		open_pairing_locked();
		k_mutex_unlock(&tg_lock);
		LOG_INF("pairing window open");
		mode_kick();
		return len;
	case CMD_KEY:
		if (len != 2 || p[1] < SPECIAL_ENTER || p[1] > SPECIAL_ESCAPE) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		job.is_key = true;
		job.is_combo = false;
		job.is_media = false;
		job.len = 1;
		job.data[0] = p[1];
		k_msgq_put(&typing_q, &job, K_NO_WAIT);
		return len;
	case CMD_KEY_COMBO: /* target, then 1-8 steps of (modifiers, HID key) */
		if (len < 4 || len > 2 + 2 * COMBO_MAX_STEPS || len % 2 != 0 ||
		    (targets_index(p[1]) == NO_SLOT && p[1] != TARGET_BROADCAST)) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		for (uint16_t i = 3; i < len; i += 2) {
			if (p[i] == 0) {
				return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
			}
		}
		job.is_key = false;
		job.is_combo = true;
		job.is_media = false;
		job.len = len - 1;
		memcpy(job.data, &p[1], len - 1);
		k_msgq_put(&typing_q, &job, K_NO_WAIT);
		return len;
	case CMD_HOST_ACTION: /* target, kind, argument: forwarded to the desktop client */
		if (len < 3 || len > 3 + HOST_ARG_MAX || p[2] == 0 ||
		    (targets_index(p[1]) < 0 && p[1] != TARGET_BROADCAST)) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		return queue_host_action(p, len) ? len : BT_GATT_ERR(BT_ATT_ERR_PREPARE_QUEUE_FULL);
	case CMD_MANDO: { /* slot, then the Mando report */
		uint8_t slot, report[MANDO_REPORT_LEN];

		if (!mando_parse(&p[1], len - 1, SLOT_COUNT, TARGET_USB, &slot, report)) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		mando_set(slot, report);
		return len;
	}
	case CMD_MEDIA: { /* target, then a Consumer Control usage */
		uint8_t target;
		uint16_t usage;

		if (!media_parse(&p[1], len - 1, &target, &usage) ||
		    (targets_index(target) == NO_SLOT && target != TARGET_BROADCAST)) {
			return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
		}
		job.is_key = false;
		job.is_combo = false;
		job.is_media = true;
		job.len = 3;
		memcpy(job.data, &p[1], 3);
		k_msgq_put(&typing_q, &job, K_NO_WAIT);
		return len;
	}
	default:
		return BT_GATT_ERR(ATT_ERR_UNKNOWN_TYPE);
	}
}


static uint16_t connected_mask(void)
{
	uint16_t m = 0;

	for (int i = 0; i < SLOT_COUNT; i++) {
		m |= slot_conn[i] ? BIT(i) : 0;
	}
	return m | (vk_usb_mounted() ? BIT(USB_SLOT) : 0);
}

static void status_value(uint8_t out[STATUS_LEN])
{
	k_mutex_lock(&tg_lock, K_FOREVER);
	out[0] = PROTOCOL_VERSION;
	out[1] = tg.active;
	uint16_t connected = connected_mask();

	out[2] = (uint8_t)connected; /* Bluetooth slots 0-7; USB is byte 4 bit 5 */
	out[3] = 0xFF; /* battery unknown until PR9 */
	struct mode m = mode_now();
	int64_t left_s = (pairing_until_ms - k_uptime_get() + 999) / MSEC_PER_SEC;

	out[4] = (typing ? BIT(0) : 0) | (m.pairing ? BIT(1) : 0) | (m.sleeping ? BIT(3) : 0) |
		 (atomic_get(&ptt_slots) ? BIT(4) : 0) | ((connected & BIT(USB_SLOT)) ? BIT(5) : 0);
	out[5] = last_dropped;
	out[6] = rx.dropped;
	out[7] = !m.pairing ? 0 : !tg.has_ctrl ? 255 : (uint8_t)CLAMP(left_s, 0, 255);
	k_mutex_unlock(&tg_lock);
}

static void targets_value(uint8_t out[TARGETS_VALUE_LEN])
{
	k_mutex_lock(&tg_lock, K_FOREVER);
	targets_encode(&tg, connected_mask(), out);
	k_mutex_unlock(&tg_lock);
}

static ssize_t read_status(struct bt_conn *conn, const struct bt_gatt_attr *attr, void *buf,
			   uint16_t len, uint16_t offset)
{
	/* Only the app reads these, so reading identifies the control phone too. */
	if (!mark_control(conn)) {
		return BT_GATT_ERR(BT_ATT_ERR_READ_NOT_PERMITTED);
	}
	uint8_t v[STATUS_LEN];

	status_value(v);
	return bt_gatt_attr_read(conn, attr, buf, len, offset, v, sizeof(v));
}

static ssize_t read_targets(struct bt_conn *conn, const struct bt_gatt_attr *attr, void *buf,
			    uint16_t len, uint16_t offset)
{
	/* Only the app reads these, so reading identifies the control phone too. */
	if (!mark_control(conn)) {
		return BT_GATT_ERR(BT_ATT_ERR_READ_NOT_PERMITTED);
	}
	uint8_t v[TARGETS_VALUE_LEN];

	targets_value(v);
	return bt_gatt_attr_read(conn, attr, buf, len, offset, v, sizeof(v));
}

static struct bt_uuid_128 vozkey_host = BT_UUID_INIT_128(
	BT_UUID_128_ENCODE(0x3f6b2c1e, 0x8d4a, 0x4b7e, 0x9c21, 0x5e0d7a4f91b3));
static struct bt_uuid_128 vozkey_focus = BT_UUID_INIT_128(
	BT_UUID_128_ENCODE(0x9a1d47c2, 0x6e3b, 0x4f08, 0xa5d6, 0x2b8c0e71f4a9));
static struct bt_uuid_128 vozkey_action = BT_UUID_INIT_128(
	BT_UUID_128_ENCODE(0xc4e8a0b2, 0x5d31, 0x4a7f, 0x8e19, 0x6b2f0d93a7c5));
static struct bt_uuid_128 vozkey_data = BT_UUID_INIT_128(
	BT_UUID_128_ENCODE(0x5b7d2e91, 0x0c46, 0x4f3a, 0x9d82, 0x71e4a6c3b0f8));

#define HOST_PTT 0x01
#define HOST_FOCUS 0x02
#define HOST_DATA 0x03

static void set_ptt(int slot, bool on)
{
	bool was = on ? atomic_or(&ptt_slots, BIT(slot)) & BIT(slot)
		      : atomic_and(&ptt_slots, ~BIT(slot)) & BIT(slot);
	if (on != was) {
		LOG_INF("slot %d push-to-talk %s", slot, on ? "on" : "off");
		notify_state();
	}
}

static int slot_of(struct bt_conn *conn)
{
	int slot = -1;

	k_mutex_lock(&tg_lock, K_FOREVER);
	for (int i = 0; i < SLOT_COUNT; i++) {
		if (slot_conn[i] == conn) {
			slot = i;
		}
	}
	k_mutex_unlock(&tg_lock);
	return slot;
}

static struct k_work data_work;

/* The slot's id in messages to the phone: 0-3, or 0xFE for USB. */
static uint8_t target_id(int slot)
{
	return slot == USB_SLOT ? TARGET_USB : slot;
}

/* One `host` message from a slot's desktop client, over Bluetooth or the USB serial port.
 * Returns 0, -EINVAL (bad length), -ENOTSUP (unknown type) or -ENOMEM (queue full, after
 * waiting `wait`). */
static int host_message(int slot, const uint8_t *p, uint16_t len, k_timeout_t wait)
{
	if (len < 1) {
		return -EINVAL;
	}
	switch (p[0]) {
	case HOST_PTT:
		if (len != 2) {
			return -EINVAL;
		}
		set_ptt(slot, p[1] != 0);
		return 0;
	case HOST_FOCUS:
		if (len - 1 > FOCUS_MAX) {
			return -EINVAL;
		}
		k_mutex_lock(&tg_lock, K_FOREVER);
		bool changed = focus_len[slot] != len - 1 || memcmp(focus[slot], &p[1], len - 1) != 0;
		memcpy(focus[slot], &p[1], len - 1);
		focus_len[slot] = len - 1;
		k_mutex_unlock(&tg_lock);
		if (changed) {
			LOG_INF("slot %d focus %.*s", slot, len - 1, (const char *)&p[1]);
			atomic_or(&focus_dirty, BIT(slot));
			notify_state();
		}
		return 0;
	case HOST_DATA: {
		if (len < 2 || len - 1 > 1 + DATA_CHUNK_MAX) {
			return -EINVAL;
		}
		struct data_chunk c = {.len = len};

		c.data[0] = target_id(slot);
		memcpy(&c.data[1], &p[1], len - 1);
		/* Full: a Bluetooth client sees the error and retries; USB waits instead. */
		if (k_msgq_put(&data_q, &c, wait) != 0) {
			return -ENOMEM;
		}
		k_work_submit(&data_work);
		return 0;
	}
	default:
		return -ENOTSUP;
	}
}

/* Desktop clients (Mac app, Deck plugin) write here over their keyboard link. */
static ssize_t write_host(struct bt_conn *conn, const struct bt_gatt_attr *attr, const void *buf,
			  uint16_t len, uint16_t offset, uint8_t flags)
{
	int slot = slot_of(conn);

	if (slot < 0) {
		return BT_GATT_ERR(BT_ATT_ERR_WRITE_NOT_PERMITTED);
	}
	if (offset != 0) {
		return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
	}
	switch (host_message(slot, buf, len, K_NO_WAIT)) {
	case 0:
		return len;
	case -ENOTSUP:
		return BT_GATT_ERR(ATT_ERR_UNKNOWN_TYPE);
	case -ENOMEM:
		return BT_GATT_ERR(BT_ATT_ERR_PREPARE_QUEUE_FULL);
	default:
		return BT_GATT_ERR(ATT_ERR_BAD_VALUE);
	}
}

/* The phone subscribes after connecting: send it every target's current focus. */
static void focus_ccc_changed(const struct bt_gatt_attr *attr, uint16_t value)
{
	if (value & BT_GATT_CCC_NOTIFY) {
		atomic_set(&focus_dirty, BIT_MASK(SLOT_COUNT + 1));
		notify_state();
	}
}

/* A burst of data chunks can use up the TX buffers for a moment: wait and try again
 * instead of dropping the notification. Runs on the system workqueue; at most ~200 ms. */
static int notify_retry(struct bt_conn *conn, const struct bt_gatt_attr *attr, const void *data,
			uint16_t len)
{
	int err;

	for (int i = 0; i < 20; i++) {
		err = bt_gatt_notify(conn, attr, data, len);
		if (err != -ENOMEM && err != -ENOBUFS) {
			return err;
		}
		k_msleep(10);
	}
	return err;
}

BT_GATT_SERVICE_DEFINE(vozkey, BT_GATT_PRIMARY_SERVICE(&vozkey_svc),
		       BT_GATT_CHARACTERISTIC(&vozkey_cmd.uuid,
					      BT_GATT_CHRC_WRITE | BT_GATT_CHRC_WRITE_WITHOUT_RESP,
					      BT_GATT_PERM_WRITE_ENCRYPT, NULL, write_cmd, NULL),
		       BT_GATT_CHARACTERISTIC(&vozkey_status.uuid,
					      BT_GATT_CHRC_READ | BT_GATT_CHRC_NOTIFY,
					      BT_GATT_PERM_READ_ENCRYPT, read_status, NULL, NULL),
		       BT_GATT_CCC(NULL, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE_ENCRYPT),
		       BT_GATT_CHARACTERISTIC(&vozkey_targets.uuid,
					      BT_GATT_CHRC_READ | BT_GATT_CHRC_NOTIFY,
					      BT_GATT_PERM_READ_ENCRYPT, read_targets, NULL, NULL),
		       BT_GATT_CCC(NULL, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE_ENCRYPT),
		       BT_GATT_CHARACTERISTIC(&vozkey_host.uuid, BT_GATT_CHRC_WRITE,
					      BT_GATT_PERM_WRITE_ENCRYPT, NULL, write_host, NULL),
		       BT_GATT_CHARACTERISTIC(&vozkey_focus.uuid, BT_GATT_CHRC_NOTIFY,
					      BT_GATT_PERM_NONE, NULL, NULL, NULL),
		       BT_GATT_CCC(focus_ccc_changed, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE_ENCRYPT),
		       BT_GATT_CHARACTERISTIC(&vozkey_action.uuid, BT_GATT_CHRC_NOTIFY,
					      BT_GATT_PERM_NONE, NULL, NULL, NULL),
		       BT_GATT_CCC(NULL, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE_ENCRYPT),
		       BT_GATT_CHARACTERISTIC(&vozkey_data.uuid, BT_GATT_CHRC_NOTIFY,
					      BT_GATT_PERM_NONE, NULL, NULL, NULL),
		       BT_GATT_CCC(NULL, BT_GATT_PERM_READ | BT_GATT_PERM_WRITE_ENCRYPT));

/* Relays client data chunks to the phone (attrs[18] is `data`). */
static void data_fn(struct k_work *w)
{
	struct data_chunk c;

	while (k_msgq_get(&data_q, &c, K_NO_WAIT) == 0) {
		struct bt_conn *ctrl = NULL;

		k_mutex_lock(&tg_lock, K_FOREVER);
		if (control_conn) {
			ctrl = bt_conn_ref(control_conn);
		}
		k_mutex_unlock(&tg_lock);
		if (ctrl) {
			int err = notify_retry(ctrl, &vozkey.attrs[18], c.data, c.len);
			if (err) {
				LOG_WRN("data from slot %u not sent: %d", c.data[0], err);
			}
			bt_conn_unref(ctrl);
		}
	}
}

/* Sends each queued panel action to the clients of its target (attrs[15] is `action`). */
static void host_action_fn(struct k_work *w)
{
	struct host_action a;

	while (k_msgq_get(&host_action_q, &a, K_NO_WAIT) == 0) {
		struct bt_conn *conns[SLOT_COUNT];
		int n = 0;

		k_mutex_lock(&tg_lock, K_FOREVER);
		for (int i = 0; i < SLOT_COUNT; i++) {
			bool wanted = a.data[0] == TARGET_BROADCAST ? targets_slot_gets_keys(&tg, i)
								      : a.data[0] == i;
			if (slot_conn[i] && wanted) {
				conns[n++] = bt_conn_ref(slot_conn[i]);
			}
		}
		bool usb = vk_client_open() && (a.data[0] == TARGET_BROADCAST
							? targets_slot_gets_keys(&tg, USB_SLOT)
							: a.data[0] == TARGET_USB);
		k_mutex_unlock(&tg_lock);
		if (usb) {
			vk_client_send(&a.data[1], a.len - 1);
		}
		if (n == 0 && !usb) {
			LOG_WRN("action %u: no connected client", a.data[1]);
		}
		for (int i = 0; i < n; i++) {
			int err = bt_gatt_notify(conns[i], &vozkey.attrs[15], &a.data[1], a.len - 1);
			if (err) {
				LOG_WRN("action %u not sent: %d (client not subscribed?)", a.data[1], err);
			}
			bt_conn_unref(conns[i]);
		}
	}
}
static K_WORK_DEFINE(host_action_work, host_action_fn);

static bool queue_host_action(const uint8_t *p, uint16_t len)
{
	struct host_action a = {.len = len - 1};

	memcpy(a.data, &p[1], len - 1);
	if (k_msgq_put(&host_action_q, &a, K_NO_WAIT) != 0) {
		return false;
	}
	k_work_submit(&host_action_work);
	return true;
}

/* Status and targets go only to the control link; notify runs on the system workqueue. */
static void notify_fn(struct k_work *w)
{
	uint8_t st[STATUS_LEN], tv[TARGETS_VALUE_LEN];
	struct bt_conn *ctrl = NULL;

	status_value(st);
	targets_value(tv);
	k_mutex_lock(&tg_lock, K_FOREVER);
	if (control_conn) {
		ctrl = bt_conn_ref(control_conn);
	}
	k_mutex_unlock(&tg_lock);
	if (!ctrl) {
		return;
	}
	bt_gatt_notify(ctrl, &vozkey.attrs[4], st, sizeof(st));
	/* All 9 records pass the MTU: whole records per notification; the phone merges by id. */
	uint16_t room = bt_gatt_get_mtu(ctrl) - 3;
	size_t per = MAX(1, room / TARGET_RECORD_LEN) * TARGET_RECORD_LEN;

	for (size_t off = 0; off < sizeof(tv); off += per) {
		bt_gatt_notify(ctrl, &vozkey.attrs[7], &tv[off], MIN(per, sizeof(tv) - off));
	}
	/* focus: [slot, app name UTF-8], one notification per target that changed. */
	atomic_val_t dirty = atomic_clear(&focus_dirty);
	for (int i = 0; i <= USB_SLOT; i++) {
		if (dirty & BIT(i)) {
			uint8_t fv[1 + FOCUS_MAX];
			k_mutex_lock(&tg_lock, K_FOREVER);
			fv[0] = target_id(i);
			memcpy(&fv[1], focus[i], focus_len[i]);
			size_t n = 1 + focus_len[i];
			k_mutex_unlock(&tg_lock);
			if (notify_retry(ctrl, &vozkey.attrs[12], fv, n) != 0) {
				atomic_or(&focus_dirty, BIT(i)); /* sent with the next state change */
			}
		}
	}
	bt_conn_unref(ctrl);
}
static K_WORK_DEFINE(notify_work, notify_fn);

static void notify_state(void)
{
	k_work_submit(&notify_work);
}

/* ---- HID service ---- */

static void protocol_mode_changed(struct bt_conn *conn, enum bt_hids_protocol_mode protocol)
{
	LOG_INF("%s protocol mode %s", bt_conn_dst_str(conn),
		protocol == BT_HIDS_PROTOCOL_BOOT ? "boot" : "report");
}

#define LED_KANA BIT(4)

/* A host's LED output report: the Kana LED is a push-to-talk button too. */
static void leds_changed(struct bt_conn *conn, uint8_t leds)
{
	int slot = slot_of(conn);

	if (slot >= 0) {
		set_ptt(slot, leds & LED_KANA);
	}
}

static int set_report(struct bt_conn *conn, enum bt_hids_report_type type, uint8_t id,
		      const uint8_t *data, uint16_t len)
{
	if (type == BT_HIDS_REPORT_TYPE_OUTPUT && id == REPORT_ID_KBD && len >= 1) {
		leds_changed(conn, data[0]);
	}
	return 0;
}

static int set_boot_report(struct bt_conn *conn, enum bt_hids_boot_report report, const void *data,
			   uint16_t len)
{
	if (report == BT_HIDS_BOOT_REPORT_KEYBOARD_OUTPUT && len >= 1) {
		leds_changed(conn, *(const uint8_t *)data);
	}
	return 0;
}

static const struct bt_hids_cb hids_cb = {
	.set_report = set_report,
	.protocol_mode_changed = protocol_mode_changed,
	.set_boot_report = set_boot_report,
};

static const struct bt_hids_register_param hids_param = {
	.bcd_hid = 0x0111,
	.country_code = 0x00,
	.flags = BT_HIDS_INFO_FLAG_REMOTE_WAKE | BT_HIDS_INFO_FLAG_NORMALLY_CONNECTABLE,
	.report_map = report_map,
	.report_map_len = sizeof(report_map),
	.input_report_ids = {REPORT_ID_KBD, REPORT_ID_MANDO, REPORT_ID_MEDIA},
	.output_report_ids = {REPORT_ID_KBD},
	.cb = &hids_cb,
};

/* ---- Advertising and connection lifecycle ---- */



static void connected(struct bt_conn *conn, uint8_t err)
{
	if (err != 0U) {
		LOG_ERR("connect failed 0x%02x %s", err, bt_hci_err_to_str(err));
		return;
	}
	LOG_INF("connected %s", bt_conn_dst_str(conn));
	k_work_submit(&resume_work);
	int ret = bt_conn_set_security(conn, BT_SECURITY_L2);
	if (ret != 0 && ret != -EALREADY) {
		LOG_WRN("security request failed (%d)", ret);
	}
}

static void disconnected(struct bt_conn *conn, uint8_t reason)
{
	LOG_INF("disconnected %s 0x%02x %s", bt_conn_dst_str(conn), reason,
		bt_hci_err_to_str(reason));
	k_mutex_lock(&tg_lock, K_FOREVER);
	for (int i = 0; i < SLOT_COUNT; i++) {
		if (slot_conn[i] == conn) {
			bt_conn_unref(slot_conn[i]);
			slot_conn[i] = NULL;
			atomic_and(&ptt_slots, ~BIT(i));
			focus_len[i] = 0;
			atomic_or(&focus_dirty, BIT(i));
		}
	}
	bool was_control = control_conn == conn;
	if (was_control) {
		bt_conn_unref(control_conn);
		control_conn = NULL;
	}
	k_mutex_unlock(&tg_lock);
	if (was_control) {
		k_work_reschedule(&mando_release, K_NO_WAIT);
	}
	notify_state();
}

static void security_changed(struct bt_conn *conn, bt_security_t level, enum bt_security_err err)
{
	if (err == BT_SECURITY_ERR_SUCCESS && on_ctrl_id(conn)) {
		LOG_INF("security %s level %u, control identity", bt_conn_dst_str(conn), level);
		mark_control_as(conn, false);
	} else if (err == BT_SECURITY_ERR_SUCCESS) {
		struct vk_addr a = addr_of(conn);

		k_mutex_lock(&tg_lock, K_FOREVER);
		int before = targets_find(&tg, &a);
		int slot = targets_on_secure(&tg, &a);
		if (slot != NO_SLOT && slot_conn[slot] == NULL) {
			slot_conn[slot] = bt_conn_ref(conn);
		}
		targets_touch(&tg, slot, uptime_s());
		uint16_t up = 0;
		for (int i = 0; i < SLOT_COUNT; i++) {
			up |= slot_conn[i] ? BIT(i) : 0;
		}
		int evict = targets_evict_slot(&tg, up, slot);
		struct bt_conn *drop = evict != NO_SLOT ? bt_conn_ref(slot_conn[evict]) : NULL;
		k_mutex_unlock(&tg_lock);
		LOG_INF("security %s level %u, slot %d", bt_conn_dst_str(conn), level, slot);
		if (drop) {
			/* Over LIVE_MAX: the least recently used host sleeps until it is woken. */
			LOG_INF("slot %d goes to sleep", evict);
			bt_conn_disconnect(drop, BT_HCI_ERR_REMOTE_USER_TERM_CONN);
			bt_conn_unref(drop);
		}
		if (slot != before) {
			k_work_submit(&save_work);
		}
		if (slot != NO_SLOT && (atomic_get(&map_dirty) & BIT(slot))) {
			k_work_submit(&map_work);
		}
		notify_state();
	} else {
		LOG_ERR("security %s failed: %s (%d)", bt_conn_dst_str(conn),
			bt_security_err_to_str(err), err);
	}
}

/* The control identity is not a keyboard: iOS keeps its on-screen keyboard only if it cannot
 * read the HID service, so every HID attribute refuses a connection on CTRL_ID.
 */
static bool hid_attr(const struct bt_gatt_attr *attr)
{
	static const uint16_t hid_uuids[] = {
		BT_UUID_HIDS_INFO_VAL, BT_UUID_HIDS_REPORT_MAP_VAL, BT_UUID_HIDS_CTRL_POINT_VAL,
		BT_UUID_HIDS_REPORT_VAL, BT_UUID_HIDS_PROTOCOL_MODE_VAL,
		BT_UUID_HIDS_BOOT_KB_IN_REPORT_VAL, BT_UUID_HIDS_BOOT_KB_OUT_REPORT_VAL,
	};

	if (attr->uuid->type != BT_UUID_TYPE_16) {
		return false;
	}
	for (size_t i = 0; i < ARRAY_SIZE(hid_uuids); i++) {
		if (BT_UUID_16(attr->uuid)->val == hid_uuids[i]) {
			return true;
		}
	}
	return false;
}

static bool authorize(struct bt_conn *conn, const struct bt_gatt_attr *attr)
{
	return !(on_ctrl_id(conn) && hid_attr(attr));
}

static const struct bt_gatt_authorization_cb authz_cb = {
	.read_authorize = authorize,
	.write_authorize = authorize,
};

static void resume_on_recycle(void)
{
	k_work_submit(&resume_work);
}

BT_CONN_CB_DEFINE(conn_callbacks) = {
	.connected = connected,
	.disconnected = disconnected,
	.recycled = resume_on_recycle,
	.security_changed = security_changed,
};

/* Boot errors repeat so a console opened after boot still sees them. */
static void fatal(const char *what, int err)
{
	for (;;) {
		LOG_ERR("%s failed (%d)", what, err);
		k_sleep(K_SECONDS(2));
	}
}

/* ---- USB target ---- */

static void usb_leds(uint8_t leds)
{
	set_ptt(USB_SLOT, leds & LED_KANA);
}

static void usb_changed(void)
{
	if (!vk_usb_mounted()) {
		atomic_and(&ptt_slots, ~BIT(USB_SLOT));
	}
	notify_state();
}

static const struct vk_usb_cb usb_cb = {.leds = usb_leds, .changed = usb_changed};

/* ---- Desktop client over USB (src/client.c) ---- */

static void client_message(const uint8_t *p, size_t len)
{
	int err = host_message(USB_SLOT, p, len, K_MSEC(500));

	if (err) {
		LOG_WRN("USB client message %u dropped: %d", p[0], err);
	}
}

/* A closed port is a client that quit: forget its push to talk and its app in focus. */
static void client_open(bool open)
{
	if (open) {
		return;
	}
	set_ptt(USB_SLOT, false);
	k_mutex_lock(&tg_lock, K_FOREVER);
	focus_len[USB_SLOT] = 0;
	k_mutex_unlock(&tg_lock);
	atomic_or(&focus_dirty, BIT(USB_SLOT));
	notify_state();
}

static const struct vk_client_cb client_cb = {.message = client_message, .open = client_open};

int main(void)
{
	int err;

	k_work_init(&data_work, data_fn);
	mando_neutral(mando.report);
	err = vk_usb_init(kbd_map, sizeof(kbd_map), usb_mando_map, sizeof(usb_mando_map),
			  &usb_cb);
	if (err != 0) {
		LOG_ERR("USB init failed (%d)", err); /* no console either: the log stays empty */
	}
	err = vk_client_init(&client_cb);
	if (err != 0) {
		LOG_ERR("USB client port failed (%d)", err);
	}

	/* Give a console up to 5 s to open so boot logs are not lost. */
	const struct device *con = DEVICE_DT_GET(DT_CHOSEN(zephyr_console));
	for (int i = 0; i < 50; i++) {
		uint32_t dtr = 0;
		uart_line_ctrl_get(con, UART_LINE_CTRL_DTR, &dtr);
		if (dtr) {
			break;
		}
		k_msleep(100);
	}
	LOG_INF("VozKey boot");
	crash_report_boot();

	text_rx_init(&rx);
	targets_init(&tg);

	err = bt_hids_register(&hids_param);
	if (err != 0) {
		fatal("bt_hids_register", err);
	}
	err = report_map_per_host_init();
	if (err != 0) {
		fatal("report map per host", err);
	}
	err = bt_enable(NULL);
	if (err != 0) {
		fatal("bt_enable", err);
	}
	settings_load();
	bt_bas_set_battery_level(100);
	bt_conn_auth_cb_register(&auth_cb);
	bt_gatt_authorization_cb_register(&authz_cb);

	bt_addr_le_t ids[CONFIG_BT_ID_MAX];
	size_t n_ids = ARRAY_SIZE(ids);
	bt_id_get(ids, &n_ids);
	if (n_ids <= CTRL_ID) {
		err = bt_id_create(NULL, NULL);
		LOG_INF("control identity created (%d)", err);
	}
	/* The control phone bonds to CTRL_ID only; an older bond on the keyboard identity would
	 * make SMP refuse its pairing there.
	 */
	if (tg.has_ctrl) {
		bt_unpair(KBD_ID, (const bt_addr_le_t *)&tg.ctrl);
	}
	struct bt_le_adv_param p = *BT_LE_ADV_CONN_FAST_2;
	p.id = CTRL_ID;
	err = bt_le_ext_adv_create(&p, NULL, &ctrl_adv);
	if (err == 0) {
		err = bt_le_ext_adv_set_data(ctrl_adv, ctrl_ad, ARRAY_SIZE(ctrl_ad), NULL, 0);
	}
	if (err != 0) {
		fatal("control advertising", err);
	}
	p.id = KBD_ID;
	err = bt_le_ext_adv_create(&p, NULL, &kbd_adv);
	if (err != 0) {
		fatal("keyboard advertising", err);
	}
	mode_kick();
	return 0;
}
