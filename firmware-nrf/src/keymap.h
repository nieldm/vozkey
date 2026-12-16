/* Text to HID key presses for the target's layout (docs/protocol.md: 0 = US, 1 = ES, 2 = US Mac).
 * Pure C, no Zephyr, so firmware-nrf/tests builds it on the host.
 */
#pragma once
#include <stddef.h>
#include <stdint.h>

enum layout {
	LAYOUT_US = 0,
	LAYOUT_ES = 1,
	LAYOUT_US_MAC = 2, /* US keys plus macOS Option combos for ¿ ¡ ñ and accents */
};

#define MOD_SHIFT 0x02
#define MOD_ALTGR 0x40 /* Right Alt */

struct key_press {
	uint8_t mod;
	uint8_t key;
};

/* One character is at most three taps: "…" becomes "...". */
#define KEY_SEQ_MAX 3

struct key_seq {
	uint8_t n;
	struct key_press k[KEY_SEQ_MAX];
};

enum map_result {
	MAP_EXACT,       /* typed as written */
	MAP_SUBSTITUTED, /* typed as a close ASCII stand-in, e.g. á -> a on US, « -> " */
	MAP_DROPPED,     /* nothing typed, e.g. emoji */
};

enum map_result keymap_map(enum layout layout, uint32_t cp, struct key_seq *out);

/* Decodes one UTF-8 character from s[0..len). Returns the bytes consumed (>= 1 when
 * len > 0). Malformed input yields U+FFFD for one byte, so callers always advance.
 */
size_t utf8_next(const uint8_t *s, size_t len, uint32_t *cp);
