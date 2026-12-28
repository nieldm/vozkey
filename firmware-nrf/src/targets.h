/* Target slots: which bonded host sits in which of the 8 Bluetooth slots, its layout and chat
 * mode, the active target, and the control (iPhone) address. At most LIVE_MAX of them hold a
 * connection at once; the rest sleep until woken. Pure data; main.c persists it.
 */
#ifndef VOZKEY_TARGETS_H
#define VOZKEY_TARGETS_H

#include <stdbool.h>
#include <stdint.h>

#define SLOT_COUNT 8
/* Bluetooth slots connected at once: the radio serves these and the phone. */
#define LIVE_MAX 4
#define TARGET_USB 0xFE
#define TARGET_BROADCAST 0xFF
#define NO_SLOT (-1)
/* The USB target keeps its settings in the slot after the Bluetooth ones. */
#define USB_SLOT SLOT_COUNT

/* Same layout as Zephyr's bt_addr_le_t (type + 6 bytes), kept free of Zephyr for host tests. */
struct vk_addr {
	uint8_t b[7];
};

#define ICON_LEN 8
#define NAME_LEN 17

struct slot {
	bool used;
	uint8_t layout;
	uint8_t chat;
	struct vk_addr addr;
	uint8_t icon[ICON_LEN]; /* UTF-8, zero-padded */
	uint8_t name[NAME_LEN]; /* UTF-8, zero-padded */
	uint8_t wake_only;      /* 1: connects only while VozKey wakes it */
	uint8_t mando_off;      /* 1: the host reads a report map without the Mando */
	uint32_t used_at;       /* uptime s when last activated, woken or connected; not persisted */
};

struct targets {
	struct slot s[SLOT_COUNT + 1]; /* then USB_SLOT: only layout, chat, icon and name */
	uint8_t active;
	bool has_ctrl;
	struct vk_addr ctrl;
	int8_t pair_slot; /* slot a PAIR_NEW window fills next, NO_SLOT when closed; not persisted */
};

void targets_init(struct targets *t);

/* The slot index of a target id: 0-7 for Bluetooth, USB_SLOT for TARGET_USB, else NO_SLOT. */
int targets_index(uint8_t id);
int targets_find(const struct targets *t, const struct vk_addr *a);

/* An encrypted link from a host. Returns its slot, assigning one when the host is new:
 * the open pairing window's slot, else the first free slot. NO_SLOT means the control
 * link or no free slot.
 */
int targets_on_secure(struct targets *t, const struct vk_addr *a);

/* A link wrote `command`: it is the iPhone. Frees any slot it took before it was known. */
void targets_set_control(struct targets *t, const struct vk_addr *a);

bool targets_slot_gets_keys(const struct targets *t, int slot);

/* The `targets` characteristic (docs/protocol.md): one 28-byte record per slot, then USB.
 * `connected` has bit i set when slot i is connected, bit SLOT_COUNT for USB.
 */
#define TARGET_RECORD_LEN 28
#define TARGETS_VALUE_LEN (TARGET_RECORD_LEN * (SLOT_COUNT + 1))
/* Forgetting a host also clears its name and icon. */
void targets_clear_slot(struct targets *t, int slot);

/* Which disconnected slot the keyboard identity advertises to (directed, so no other host
 * sees it), or NO_SLOT. A slot being woken (bit i of `waking`) comes first. Otherwise slots
 * that reconnect on their own take turns by `turn`: none while sleeping, and none once
 * LIVE_MAX slots are connected.
 */
int targets_reconnect_slot(const struct targets *t, bool sleeping, uint8_t waking,
			   uint16_t connected, unsigned int turn);

/* Marks a slot used now (`now` in uptime seconds), so it is the last to be put to sleep. */
void targets_touch(struct targets *t, int slot, uint32_t now);

/* With more than LIVE_MAX slots connected, the one to disconnect: the least recently used,
 * never `keep` (the host that just connected) nor the active target. NO_SLOT otherwise.
 */
int targets_evict_slot(const struct targets *t, uint16_t connected, int keep);

void targets_encode(const struct targets *t, uint16_t connected, uint8_t out[TARGETS_VALUE_LEN]);

#endif
