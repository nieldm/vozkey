#include "../src/keymap.h"
#include <assert.h>
#include <stdio.h>

static void expect(char c, uint8_t mod, uint8_t key)
{
	struct key_press k;
	assert(keymap_us(c, &k));
	assert(k.mod == mod && k.key == key);
}

int main(void)
{
	expect('a', 0, 0x04);
	expect('z', 0, 0x1D);
	expect('H', 0x02, 0x0B);
	expect('1', 0, 0x1E);
	expect('0', 0, 0x27);
	expect('!', 0x02, 0x1E);
	expect(')', 0x02, 0x27);
	expect('?', 0x02, 0x38);
	expect(' ', 0, 0x2C);
	expect('\n', 0, 0x28);
	struct key_press k;
	assert(!keymap_us('\x01', &k));
	assert(!keymap_us((char)0xC3, &k));
	puts("keymap: ok");
	return 0;
}
