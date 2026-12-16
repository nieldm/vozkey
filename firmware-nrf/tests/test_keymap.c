#include "../src/keymap.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

/* Renders a whole string as "mod:key" taps, e.g. "02:16 00:2c", and counts results. */
struct render {
	char taps[1024];
	int substituted, dropped;
};

static struct render render(enum layout layout, const char *s)
{
	struct render r = {0};
	const uint8_t *p = (const uint8_t *)s;
	size_t len = strlen(s);

	while (len > 0) {
		uint32_t cp;
		size_t used = utf8_next(p, len, &cp);
		struct key_seq seq;
		enum map_result res = keymap_map(layout, cp, &seq);

		r.substituted += res == MAP_SUBSTITUTED;
		r.dropped += res == MAP_DROPPED;
		for (int i = 0; i < seq.n; i++) {
			char t[8];
			snprintf(t, sizeof(t), "%s%02x:%02x", r.taps[0] ? " " : "", seq.k[i].mod,
				 seq.k[i].key);
			strcat(r.taps, t);
		}
		p += used;
		len -= used;
	}
	return r;
}

#define EXPECT(layout, text, want, subs, drops)                                                \
	do {                                                                                   \
		struct render r = render(layout, text);                                        \
		if (strcmp(r.taps, want) != 0 || r.substituted != (subs) ||                    \
		    r.dropped != (drops)) {                                                    \
			printf("FAIL %s \"%s\"\n  got  %s (subs %d, drops %d)\n  want %s\n",  \
			       #layout, text, r.taps, r.substituted, r.dropped, want);         \
			return 1;                                                              \
		}                                                                              \
	} while (0)

int main(void)
{
	/* US Mac: Option combos. ¿ = ⌥⇧/, á = ⌥e a, Ñ = ⌥n ⇧n, ü = ⌥u u. */
	EXPECT(LAYOUT_US_MAC, "¿Qué?", "06:38 02:14 00:18 04:08 00:08 02:38", 0, 0);
	EXPECT(LAYOUT_US_MAC, "¡Ñu!", "04:1e 04:11 02:11 00:18 02:1e", 0, 0);
	EXPECT(LAYOUT_US_MAC, "Ü", "04:18 02:18", 0, 0);

	/* ASCII on US. */
	EXPECT(LAYOUT_US, "hola", "00:0b 00:12 00:0f 00:04", 0, 0);
	EXPECT(LAYOUT_US, "Hi!", "02:0b 00:0c 02:1e", 0, 0);
	EXPECT(LAYOUT_US, "a@b.c?", "00:04 02:1f 00:05 00:37 00:06 02:38", 0, 0);
	EXPECT(LAYOUT_US, "0\n", "00:27 00:28", 0, 0);

	/* The plan's sentence on ES: ¿ = S+'=' key, é = dead acute + e, ñ = ';' key, ¡ = '=' key, Ñ = S+';'. */
	EXPECT(LAYOUT_ES, "¿Qué tal, señor? ¡Ñu!",
	       "02:2e 02:14 00:18 00:34 00:08 00:2c 00:17 00:04 00:0f 00:36 00:2c 00:16 00:08 00:33 "
	       "00:12 00:15 02:2d 00:2c 00:2e 02:33 00:18 02:1e",
	       0, 0);
	/* Same on US: é->e, ñ->n, Ñ->N substituted; ¿ ¡ have no stand-in and are dropped. */
	EXPECT(LAYOUT_US, "¿Qué tal, señor? ¡Ñu!",
	       "02:14 00:18 00:08 00:2c 00:17 00:04 00:0f 00:36 00:2c 00:16 00:08 00:11 00:12 00:15 "
	       "02:38 00:2c 02:11 00:18 02:1e",
	       3, 2);

	/* Capital accents: dead acute, then Shift+letter. ü: Shift+dead (diaeresis) + u. */
	EXPECT(LAYOUT_ES, "ÁÉÍÓÚ", "00:34 02:04 00:34 02:08 00:34 02:0c 00:34 02:12 00:34 02:18", 0, 0);
	EXPECT(LAYOUT_ES, "pingüino", "00:13 00:0c 00:11 00:0a 02:34 00:18 00:0c 00:11 00:12", 0, 0);
	EXPECT(LAYOUT_ES, "à", "00:2f 00:04", 0, 0);

	/* ES symbols that differ from US. */
	EXPECT(LAYOUT_ES, "@#[]{}\\|~", "40:1f 40:20 40:2f 40:30 40:34 40:31 40:35 40:1e 40:21", 0, 0);
	EXPECT(LAYOUT_ES, "'\"?=/()-_:;<>", "00:2d 02:1f 02:2d 02:27 02:24 02:25 02:26 00:38 02:38 02:37 02:36 00:64 02:64", 0, 0);
	EXPECT(LAYOUT_ES, "^`", "02:2f 00:2c 00:2f 00:2c", 0, 0);
	EXPECT(LAYOUT_ES, "€ºª", "40:22 00:35 02:35", 0, 0);

	/* Stand-ins and drops on both layouts. */
	EXPECT(LAYOUT_ES, "«hola»", "02:1f 00:0b 00:12 00:0f 00:04 02:1f", 2, 0);
	EXPECT(LAYOUT_US, "«hola»", "02:34 00:0b 00:12 00:0f 00:04 02:34", 2, 0);
	EXPECT(LAYOUT_ES, "ya…", "00:1c 00:04 00:37 00:37 00:37", 1, 0);
	EXPECT(LAYOUT_ES, "gg 😀", "00:0a 00:0a 00:2c", 0, 1);

	/* Malformed UTF-8 never stalls and is dropped. */
	EXPECT(LAYOUT_US, "a\xC3", "00:04", 0, 1);
	EXPECT(LAYOUT_US, "\xE2\x82", "", 0, 2);
	EXPECT(LAYOUT_US, "\xC0\xAF", "", 0, 2); /* overlong '/' */

	puts("keymap: ok");
	return 0;
}
