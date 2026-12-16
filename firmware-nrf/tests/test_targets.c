#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "../src/targets.h"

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
	struct vk_addr z = A(6);
	assert(targets_on_secure(&t, &z) == NO_SLOT); /* full */

	/* routing */
	assert(targets_slot_gets_keys(&t, 0) && targets_slot_gets_keys(&t, 3));
	t.active = 1;
	assert(!targets_slot_gets_keys(&t, 0) && targets_slot_gets_keys(&t, 1));
	assert(!targets_slot_gets_keys(&t, NO_SLOT));
	assert(t.s[0].layout == 1);

	uint8_t v[TARGETS_VALUE_LEN];
	t.s[1].chat = 1;
	targets_encode(&t, 0x02, v);
	assert(v[0] == 0 && v[1] == 0x01 && v[2] == 1);          /* slot 0 paired, not connected */
	assert(v[28] == 1 && v[29] == 0x07);                     /* slot 1 paired, connected, chat */
	assert(v[112] == TARGET_USB && (v[113] & 0x02) == 0);     /* USB record, not connected */
	assert(v[3] == 0 && v[27] == 0);                         /* empty icon and name */
	memcpy(t.s[1].icon, "\xF0\x9F\x8E\xAE", 4);           /* 🎮 */
	memcpy(t.s[1].name, "Deck", 4);
	targets_encode(&t, 0x02, v);
	assert(memcmp(&v[28 + 3], "\xF0\x9F\x8E\xAE", 4) == 0 && v[28 + 7] == 0);
	assert(memcmp(&v[28 + 11], "Deck", 4) == 0 && v[28 + 15] == 0);
	targets_clear_slot(&t, 1);
	assert(t.s[1].name[0] == 0 && t.s[1].icon[0] == 0 && !t.s[1].used && t.s[1].chat == 1);

	/* allowlist: phone always; auto slots unless sleeping; wake_only slots only while waking */
	{
		struct targets w;
		struct vk_addr out[SLOT_COUNT + 1], ph = A(9), mac2 = A(10), deck2 = A(11);

		targets_init(&w);
		targets_set_control(&w, &ph);
		assert(targets_on_secure(&w, &mac2) == 0);
		assert(targets_on_secure(&w, &deck2) == 1);
		w.s[1].wake_only = 1;
		assert(targets_allowlist(&w, false, 0, out) == 2); /* phone + mac */
		assert(memcmp(&out[1], &mac2, sizeof(mac2)) == 0);
		assert(targets_allowlist(&w, true, 0, out) == 1);  /* sleeping: phone only */
		assert(targets_allowlist(&w, true, 0x02, out) == 2 && memcmp(&out[1], &deck2, sizeof(deck2)) == 0);
		targets_encode(&w, 0, v);
		assert(v[28 + 1] & 0x08);
	}

	puts("test_targets: ok");
	return 0;
}
