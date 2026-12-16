#include "targets.h"

#include <string.h>

static bool same(const struct vk_addr *x, const struct vk_addr *y)
{
	return memcmp(x->b, y->b, sizeof(x->b)) == 0;
}

void targets_init(struct targets *t)
{
	memset(t, 0, sizeof(*t));
	for (int i = 0; i < SLOT_COUNT; i++) {
		t->s[i].layout = 1; /* ES, the protocol default */
	}
	t->active = TARGET_BROADCAST;
	t->pair_slot = NO_SLOT;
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
	t->s[slot].used = true;
	t->s[slot].addr = *a;
	return slot;
}

void targets_set_control(struct targets *t, const struct vk_addr *a)
{
	int slot = targets_find(t, a);
	if (slot != NO_SLOT) {
		t->s[slot].used = false;
	}
	t->has_ctrl = true;
	t->ctrl = *a;
}

bool targets_slot_gets_keys(const struct targets *t, int slot)
{
	return slot != NO_SLOT && (t->active == TARGET_BROADCAST || t->active == slot);
}
