/* Maps text to HID key presses. PR2 covers printable ASCII on a US layout; PR3 adds UTF-8 and ES. */
#pragma once
#include <stdbool.h>
#include <stdint.h>

struct key_press {
	uint8_t mod;
	uint8_t key;
};

/* Returns false when the character has no key on the layout. */
bool keymap_us(char c, struct key_press *out);
