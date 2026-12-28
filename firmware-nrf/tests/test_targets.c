#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "../src/targets.h"

#define BIT6 0x40

static struct vk_addr A(uint8_t n)
{
	return (struct vk_addr){{0, n, n, n, n, n, n}};
}

int main(void)
{
	struct targets t;
	struct vk_addr mac = A(1), deck = A(2), phone = A(3);

	targets_init(&t);
	assert(targets_on_secure(&t, &mac) == 0);
	assert(targets_on_secure(&t, &mac) == 0); /* reconnect keeps its slot */
	assert(targets_on_secure(&t, &phone) == 1); /* phone pairs before it is known */
	targets_set_control(&t, &phone);
	assert(targets_find(&t, &phone) == NO_SLOT); /* slot freed */
	assert(targets_on_secure(&t, &phone) == NO_SLOT); /* never a target again */
	assert(targets_on_secure(&t, &deck) == 1); /* reuses the freed slot */

	/* PAIR_NEW window wins over first free, and closes after one use */
	struct vk_addr x = A(4), y = A(5);
	t.pair_slot = 3;
	assert(targets_on_secure(&t, &x) == 3);
	assert(t.pair_slot == NO_SLOT);
	assert(targets_on_secure(&t, &y) == 2);
	/* fills the rest, then full */
	for (uint8_t n = 0; n < 4; n++) {
		struct vk_addr more = A(20 + n);
		assert(targets_on_secure(&t, &more) == 4 + n);
	}
	struct vk_addr z = A(6);
	assert(targets_on_secure(&t, &z) == NO_SLOT);

	/* routing */
	assert(targets_slot_gets_keys(&t, 0) && targets_slot_gets_keys(&t, 3));
	t.active = 1;
	assert(!targets_slot_gets_keys(&t, 0) && targets_slot_gets_keys(&t, 1));
	for (int i = 4; i < SLOT_COUNT; i++) {
		targets_clear_slot(&t, i);
	}
	assert(!targets_slot_gets_keys(&t, NO_SLOT));
	assert(t.s[0].layout == 1);

	uint8_t v[TARGETS_VALUE_LEN];
	t.s[1].chat = 1;
	targets_encode(&t, 0x02, v);
	assert(v[0] == 0 && v[1] == 0x01 && v[2] == 1);          /* slot 0 paired, not connected */
	assert(v[28] == 1 && v[29] == 0x07);                     /* slot 1 paired, connected, chat */
	assert(v[224] == TARGET_USB && (v[225] & 0x02) == 0);     /* USB record, not connected */
	assert(v[3] == 0 && v[27] == 0);                         /* empty icon and name */
	memcpy(t.s[1].icon, "\xF0\x9F\x8E\xAE", 4);           /* 🎮 */
	memcpy(t.s[1].name, "Deck", 4);
	targets_encode(&t, 0x02, v);
	assert(memcmp(&v[28 + 3], "\xF0\x9F\x8E\xAE", 4) == 0 && v[28 + 7] == 0);
	assert(memcmp(&v[28 + 11], "Deck", 4) == 0 && v[28 + 15] == 0);
	/* USB: its own settings, paired while plugged in, routed by TARGET_USB */
	assert(targets_index(TARGET_USB) == USB_SLOT && targets_index(3) == 3);
	assert(targets_index(7) == 7);
	assert(targets_index(TARGET_BROADCAST) == NO_SLOT && targets_index(8) == NO_SLOT);
	t.s[USB_SLOT].chat = 1;
	t.s[USB_SLOT].layout = 2;
	memcpy(t.s[USB_SLOT].name, "Mac", 3);
	targets_encode(&t, 0x102, v);
	assert(v[224] == TARGET_USB && v[225] == 0x07 && v[226] == 2);
	assert(memcmp(&v[224 + 11], "Mac", 3) == 0);
	assert(v[7 * 28] == 7); /* the last Bluetooth record */
	t.active = TARGET_USB;
	assert(targets_slot_gets_keys(&t, USB_SLOT) && !targets_slot_gets_keys(&t, 1));
	t.active = TARGET_BROADCAST;
	assert(targets_slot_gets_keys(&t, USB_SLOT));
	t.active = 1;
	assert(!targets_slot_gets_keys(&t, USB_SLOT));

	t.s[1].mando_off = 1;
	t.s[USB_SLOT].mando_off = 1; /* USB has its own interface; the flag is Bluetooth only */
	targets_encode(&t, 0x102, v);
	assert(v[29] == (0x07 | 0x10) && v[225] == 0x07);
	targets_clear_slot(&t, 1);
	assert(t.s[1].name[0] == 0 && t.s[1].icon[0] == 0 && !t.s[1].used && t.s[1].chat == 1);
	assert(t.s[1].mando_off == 1);

	/* reconnect: waking first; auto slots take turns, none while sleeping; wake_only never */
	{
		struct targets w;
		struct vk_addr ph = A(9), mac2 = A(10), deck2 = A(11), pc = A(12);

		targets_init(&w);
		targets_set_control(&w, &ph);
		assert(targets_on_secure(&w, &mac2) == 0);
		assert(targets_on_secure(&w, &deck2) == 1);
		assert(targets_on_secure(&w, &pc) == 2);
		w.s[1].wake_only = 1;
		assert(targets_reconnect_slot(&w, false, 0, 0, 0) == 0);
		assert(targets_reconnect_slot(&w, false, 0, 0, 1) == 2);
		assert(targets_reconnect_slot(&w, false, 0, 0x05, 0) == NO_SLOT); /* all auto up */
		assert(targets_reconnect_slot(&w, true, 0, 0, 0) == NO_SLOT);
		assert(targets_reconnect_slot(&w, true, 0x02, 0, 0) == 1);
		assert(targets_reconnect_slot(&w, false, 0x02, 0x02, 0) == 0); /* woken and up */
		targets_encode(&w, 0, v);
		assert(v[28 + 1] & 0x08);
	}

	/* live cap: with LIVE_MAX up, only a woken slot gets the advertising */
	{
		struct targets w;
		struct vk_addr ph = A(30);

		targets_init(&w);
		targets_set_control(&w, &ph);
		for (uint8_t n = 0; n < SLOT_COUNT; n++) {
			struct vk_addr h = A(31 + n);
			assert(targets_on_secure(&w, &h) == n);
		}
		assert(targets_reconnect_slot(&w, false, 0, 0x07, 0) == 3); /* room for a fourth */
		assert(targets_reconnect_slot(&w, false, 0, 0x0F, 0) == NO_SLOT); /* full */
		assert(targets_reconnect_slot(&w, false, BIT6, 0x0F, 0) == 6);   /* woken anyway */
		assert(targets_reconnect_slot(&w, false, 0, 0x10F, 0) == NO_SLOT); /* USB bit ignored */

		/* evict: least recently used, never the new host nor the active one */
		for (int i = 0; i < SLOT_COUNT; i++) {
			targets_touch(&w, i, 100 + i);
		}
		targets_touch(&w, 0, 10); /* slot 0 is the oldest */
		assert(targets_evict_slot(&w, 0x0F, NO_SLOT) == NO_SLOT); /* at the cap: nothing */
		assert(targets_evict_slot(&w, 0x4F, 6) == 0);
		w.active = 0;
		assert(targets_evict_slot(&w, 0x4F, 6) == 1); /* active kept: next oldest */
		w.active = TARGET_USB;
		assert(targets_evict_slot(&w, 0x14F, 0) == 1); /* the new host is kept */
		targets_touch(&w, SLOT_COUNT, 1);              /* USB and out of range: ignored */
	}

	puts("test_targets: ok");
	return 0;
}
