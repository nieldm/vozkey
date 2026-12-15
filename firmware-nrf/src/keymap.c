#include "keymap.h"

#define SHIFT 0x02

/* HID usage IDs for '0'..'9' are 0x27,0x1E..0x26. */
static const char unshifted[] = "`1234567890-=[]\\;',./";
static const char shifted[] = "~!@#$%^&*()_+{}|:\"<>?";
static const uint8_t punct_keys[] = {0x35, 0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23, 0x24,
				     0x25, 0x26, 0x27, 0x2D, 0x2E, 0x2F, 0x30, 0x31,
				     0x33, 0x34, 0x36, 0x37, 0x38};

bool keymap_us(char c, struct key_press *out)
{
	out->mod = 0;
	if (c >= 'a' && c <= 'z') {
		out->key = 0x04 + (c - 'a');
		return true;
	}
	if (c >= 'A' && c <= 'Z') {
		out->mod = SHIFT;
		out->key = 0x04 + (c - 'A');
		return true;
	}
	if (c == ' ') {
		out->key = 0x2C;
		return true;
	}
	if (c == '\n') {
		out->key = 0x28;
		return true;
	}
	for (unsigned i = 0; i < sizeof(punct_keys); i++) {
		if (c == unshifted[i]) {
			out->key = punct_keys[i];
			return true;
		}
		if (c == shifted[i]) {
			out->mod = SHIFT;
			out->key = punct_keys[i];
			return true;
		}
	}
	return false;
}
