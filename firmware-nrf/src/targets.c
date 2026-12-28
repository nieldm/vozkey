#include "targets.h"

#include <string.h>

static bool same(const struct vk_addr *x, const struct vk_addr *y)
{
	return memcmp(x->b, y->b, sizeof(x->b)) == 0;
}

void targets_init(struct targets *t)
{
	memset(t, 0, sizeof(*t));
	for (int i = 0; i <= USB_SLOT; i++) {
		t->s[i].layout = 1; /* ES, the protocol default */
	}
	t->active = TARGET_BROADCAST;
	t->pair_slot = NO_SLOT;
}

int targets_index(uint8_t id)
{
	return id < SLOT_COUNT ? id : id == TARGET_USB ? USB_SLOT : NO_SLOT;
}

int targets_find(const struct targets *t, const struct vk_addr *a)
{
	for (int i = 0; i < SLOT_COUNT; i++) {
		if (t->s[i].used && same(&t->s[i].addr, a)) {
			return i;
		}
	}
	return NO_SLOT;
}

int targets_on_secure(struct targets *t, const struct vk_addr *a)
{
	if (t->has_ctrl && same(&t->ctrl, a)) {
		return NO_SLOT;
	}
	int slot = targets_find(t, a);
	if (slot != NO_SLOT) {
		return slot;
	}
	if (t->pair_slot != NO_SLOT) {
		slot = t->pair_slot;
		t->pair_slot = NO_SLOT;
	} else {
		for (int i = 0; i < SLOT_COUNT && slot == NO_SLOT; i++) {
			slot = t->s[i].used ? NO_SLOT : i;
		}
		if (slot == NO_SLOT) {
			return NO_SLOT;
		}
	}
	targets_clear_slot(t, slot);
	t->s[slot].used = true;
	t->s[slot].addr = *a;
	return slot;
}

void targets_set_control(struct targets *t, const struct vk_addr *a)
{
	int slot = targets_find(t, a);
	if (slot != NO_SLOT) {
		targets_clear_slot(t, slot);
	}
	t->has_ctrl = true;
	t->ctrl = *a;
}

bool targets_slot_gets_keys(const struct targets *t, int slot)
{
	return slot != NO_SLOT && (t->active == TARGET_BROADCAST || targets_index(t->active) == slot);
}

void targets_encode(const struct targets *t, uint16_t connected, uint8_t out[TARGETS_VALUE_LEN])
{
	memset(out, 0, TARGETS_VALUE_LEN);
	for (int i = 0; i <= SLOT_COUNT; i++) {
		uint8_t *r = &out[i * TARGET_RECORD_LEN];
		bool usb = i == SLOT_COUNT;

		r[0] = usb ? TARGET_USB : (uint8_t)i;
		bool up = (connected >> i) & 1;

		/* USB needs no pairing: plugged in counts as paired. */
		r[1] = (uint8_t)(((usb ? up : t->s[i].used) ? 1 : 0) | up << 1 | (t->s[i].chat & 1) << 2 |
				 (usb ? 0 : (t->s[i].wake_only & 1) << 3 | (t->s[i].mando_off & 1) << 4));
		r[2] = t->s[i].layout;
		memcpy(&r[3], t->s[i].icon, ICON_LEN);
		memcpy(&r[3 + ICON_LEN], t->s[i].name, NAME_LEN);
	}
}

void targets_clear_slot(struct targets *t, int slot)
{
	uint8_t layout = t->s[slot].layout, chat = t->s[slot].chat, mando_off = t->s[slot].mando_off;

	/* Layout, chat mode and Mando describe the slot's use and survive a re-pair; the host's
	 * identity does not. */
	memset(&t->s[slot], 0, sizeof(t->s[slot]));
	t->s[slot].layout = layout;
	t->s[slot].chat = chat;
	t->s[slot].mando_off = mando_off;
}

static int live_count(uint16_t connected)
{
	int n = 0;

	for (int i = 0; i < SLOT_COUNT; i++) {
		n += (connected >> i) & 1;
	}
	return n;
}

int targets_reconnect_slot(const struct targets *t, bool sleeping, uint8_t waking,
			   uint16_t connected, unsigned int turn)
{
	int candidates[SLOT_COUNT];
	int n = 0;
	bool room = live_count(connected) < LIVE_MAX;

	for (int i = 0; i < SLOT_COUNT; i++) {
		bool down = t->s[i].used && !((connected >> i) & 1);

		if (down && ((waking >> i) & 1)) {
			return i;
		}
		if (down && !t->s[i].wake_only && !sleeping && room) {
			candidates[n++] = i;
		}
	}
	return n == 0 ? NO_SLOT : candidates[turn % n];
}

void targets_touch(struct targets *t, int slot, uint32_t now)
{
	if (slot >= 0 && slot < SLOT_COUNT) {
		t->s[slot].used_at = now;
	}
}

int targets_evict_slot(const struct targets *t, uint16_t connected, int keep)
{
	if (live_count(connected) <= LIVE_MAX) {
		return NO_SLOT;
	}
	int active = targets_index(t->active);
	int oldest = NO_SLOT;

	for (int i = 0; i < SLOT_COUNT; i++) {
		if (!((connected >> i) & 1) || i == keep || i == active) {
			continue;
		}
		if (oldest == NO_SLOT || t->s[i].used_at < t->s[oldest].used_at) {
			oldest = i;
		}
	}
	return oldest;
}
