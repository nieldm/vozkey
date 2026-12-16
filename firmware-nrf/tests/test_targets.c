#include <assert.h>
#include <stdio.h>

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

	puts("test_targets: ok");
	return 0;
}
