#include "keymap.h"

#define S MOD_SHIFT
#define AG MOD_ALTGR
#define OPT 0x04 /* Left Alt: Option on a Mac */

/* HID usage IDs by physical key position (US names). */
enum {
	K_A = 0x04, K_1 = 0x1E, K_2, K_3, K_4, K_5, K_6, K_7, K_8, K_9, K_0,
	K_ENTER = 0x28, K_TAB = 0x2B, K_SPACE = 0x2C, K_MINUS, K_EQUAL, K_LBRACKET, K_RBRACKET,
	K_BACKSLASH, K_SEMICOLON = 0x33, K_APOSTROPHE, K_GRAVE, K_COMMA, K_PERIOD, K_SLASH,
	K_ISO_EXTRA = 0x64, /* key left of Z on ISO boards: < > on ES */
};

/* Printable ASCII 0x20..0x7E. A zero key means "not a single tap on this layout". */
struct ascii_entry {
	uint8_t mod, key;
};

static const struct ascii_entry us_ascii[95] = {
	[' ' - 32] = {0, K_SPACE},     ['!' - 32] = {S, K_1},          ['"' - 32] = {S, K_APOSTROPHE},
	['#' - 32] = {S, K_3},         ['$' - 32] = {S, K_4},          ['%' - 32] = {S, K_5},
	['&' - 32] = {S, K_7},         ['\'' - 32] = {0, K_APOSTROPHE}, ['(' - 32] = {S, K_9},
	[')' - 32] = {S, K_0},         ['*' - 32] = {S, K_8},          ['+' - 32] = {S, K_EQUAL},
	[',' - 32] = {0, K_COMMA},     ['-' - 32] = {0, K_MINUS},      ['.' - 32] = {0, K_PERIOD},
	['/' - 32] = {0, K_SLASH},     [':' - 32] = {S, K_SEMICOLON},  [';' - 32] = {0, K_SEMICOLON},
	['<' - 32] = {S, K_COMMA},     ['=' - 32] = {0, K_EQUAL},      ['>' - 32] = {S, K_PERIOD},
	['?' - 32] = {S, K_SLASH},     ['@' - 32] = {S, K_2},          ['[' - 32] = {0, K_LBRACKET},
	['\\' - 32] = {0, K_BACKSLASH}, [']' - 32] = {0, K_RBRACKET},  ['^' - 32] = {S, K_6},
	['_' - 32] = {S, K_MINUS},     ['`' - 32] = {0, K_GRAVE},      ['{' - 32] = {S, K_LBRACKET},
	['|' - 32] = {S, K_BACKSLASH}, ['}' - 32] = {S, K_RBRACKET},   ['~' - 32] = {S, K_GRAVE},
};

/* Spanish (Spain) ISO, as Linux/Windows lay it out. ^ and ` are dead keys: see below. */
static const struct ascii_entry es_ascii[95] = {
	[' ' - 32] = {0, K_SPACE},    ['!' - 32] = {S, K_1},          ['"' - 32] = {S, K_2},
	['#' - 32] = {AG, K_3},       ['$' - 32] = {S, K_4},          ['%' - 32] = {S, K_5},
	['&' - 32] = {S, K_6},        ['\'' - 32] = {0, K_MINUS},     ['(' - 32] = {S, K_8},
	[')' - 32] = {S, K_9},        ['*' - 32] = {S, K_RBRACKET},   ['+' - 32] = {0, K_RBRACKET},
	[',' - 32] = {0, K_COMMA},    ['-' - 32] = {0, K_SLASH},      ['.' - 32] = {0, K_PERIOD},
	['/' - 32] = {S, K_7},        [':' - 32] = {S, K_PERIOD},     [';' - 32] = {S, K_COMMA},
	['<' - 32] = {0, K_ISO_EXTRA}, ['=' - 32] = {S, K_0},         ['>' - 32] = {S, K_ISO_EXTRA},
	['?' - 32] = {S, K_MINUS},    ['@' - 32] = {AG, K_2},         ['[' - 32] = {AG, K_LBRACKET},
	['\\' - 32] = {AG, K_GRAVE},  [']' - 32] = {AG, K_RBRACKET},  ['_' - 32] = {S, K_SLASH},
	['{' - 32] = {AG, K_APOSTROPHE}, ['|' - 32] = {AG, K_1},      ['}' - 32] = {AG, K_BACKSLASH},
	['~' - 32] = {AG, K_4},
};

/* ES dead keys, pressed before the base letter (or before space for the bare mark). */
enum accent { ACUTE, GRAVE, CIRCUMFLEX, DIAERESIS };
static const struct key_press es_dead[] = {
	[ACUTE] = {0, K_APOSTROPHE},
	[GRAVE] = {0, K_LBRACKET},
	[CIRCUMFLEX] = {S, K_LBRACKET},
	[DIAERESIS] = {S, K_APOSTROPHE},
};

/* Accented vowels: code point, accent, ASCII base. */
static const struct {
	uint16_t cp;
	uint8_t accent;
	char base;
} accented[] = {
	{0xE1, ACUTE, 'a'}, {0xE9, ACUTE, 'e'}, {0xED, ACUTE, 'i'}, {0xF3, ACUTE, 'o'}, {0xFA, ACUTE, 'u'},
	{0xC1, ACUTE, 'A'}, {0xC9, ACUTE, 'E'}, {0xCD, ACUTE, 'I'}, {0xD3, ACUTE, 'O'}, {0xDA, ACUTE, 'U'},
	{0xE0, GRAVE, 'a'}, {0xE8, GRAVE, 'e'}, {0xEC, GRAVE, 'i'}, {0xF2, GRAVE, 'o'}, {0xF9, GRAVE, 'u'},
	{0xC0, GRAVE, 'A'}, {0xC8, GRAVE, 'E'}, {0xCC, GRAVE, 'I'}, {0xD2, GRAVE, 'O'}, {0xD9, GRAVE, 'U'},
	{0xE2, CIRCUMFLEX, 'a'}, {0xEA, CIRCUMFLEX, 'e'}, {0xEE, CIRCUMFLEX, 'i'}, {0xF4, CIRCUMFLEX, 'o'},
	{0xFB, CIRCUMFLEX, 'u'}, {0xC2, CIRCUMFLEX, 'A'}, {0xCA, CIRCUMFLEX, 'E'}, {0xCE, CIRCUMFLEX, 'I'},
	{0xD4, CIRCUMFLEX, 'O'}, {0xDB, CIRCUMFLEX, 'U'},
	{0xE4, DIAERESIS, 'a'}, {0xEB, DIAERESIS, 'e'}, {0xEF, DIAERESIS, 'i'}, {0xF6, DIAERESIS, 'o'},
	{0xFC, DIAERESIS, 'u'}, {0xC4, DIAERESIS, 'A'}, {0xCB, DIAERESIS, 'E'}, {0xCF, DIAERESIS, 'I'},
	{0xD6, DIAERESIS, 'O'}, {0xDC, DIAERESIS, 'U'},
};

/* macOS US: Option dead keys, then the base letter. */
static const struct key_press mac_dead[] = {
	[ACUTE] = {OPT, K_A + ('e' - 'a')},
	[GRAVE] = {OPT, K_GRAVE},
	[CIRCUMFLEX] = {OPT, K_A + ('i' - 'a')},
	[DIAERESIS] = {OPT, K_A + ('u' - 'a')},
};

/* macOS US: characters typed with Option; n == 2 means dead key + second tap. */
static const struct {
	uint16_t cp;
	uint8_t n;
	struct key_press k[2];
} mac_extra[] = {
	{0xF1, 2, {{OPT, K_A + ('n' - 'a')}, {0, K_A + ('n' - 'a')}}}, /* ñ */
	{0xD1, 2, {{OPT, K_A + ('n' - 'a')}, {S, K_A + ('n' - 'a')}}}, /* Ñ */
	{0xBF, 1, {{OPT | S, K_SLASH}}},                               /* ¿ */
	{0xA1, 1, {{OPT, K_1}}},                                       /* ¡ */
	{0xE7, 1, {{OPT, K_A + ('c' - 'a')}}},                         /* ç */
	{0xC7, 1, {{OPT | S, K_A + ('c' - 'a')}}},                     /* Ç */
	{0xBA, 1, {{OPT, K_0}}},                                       /* º */
	{0xAA, 1, {{OPT, K_9}}},                                       /* ª */
	{0x20AC, 1, {{OPT | S, K_2}}},                                 /* € */
};

/* Single keys on ES that have no ASCII form. */
static const struct {
	uint16_t cp;
	struct key_press k;
} es_extra[] = {
	{0xF1, {0, K_SEMICOLON}},  /* ñ */
	{0xD1, {S, K_SEMICOLON}},  /* Ñ */
	{0xE7, {0, K_BACKSLASH}},  /* ç */
	{0xC7, {S, K_BACKSLASH}},  /* Ç */
	{0xA1, {0, K_EQUAL}},      /* ¡ */
	{0xBF, {S, K_EQUAL}},      /* ¿ */
	{0xBA, {0, K_GRAVE}},      /* º */
	{0xAA, {S, K_GRAVE}},      /* ª */
	{0xB7, {S, K_3}},          /* · */
	{0xAC, {AG, K_6}},         /* ¬ */
	{0x20AC, {AG, K_5}},       /* € */
};

/* Stand-ins any layout can type. */
static const struct {
	uint16_t cp;
	const char *ascii;
} substitutes[] = {
	{0xAB, "\""}, {0xBB, "\""}, {0x201C, "\""}, {0x201D, "\""}, {0x201E, "\""},
	{0x2018, "'"}, {0x2019, "'"}, {0x201A, "'"},
	{0x2013, "-"}, {0x2014, "-"}, {0x2026, "..."}, {0xA0, " "},
	{0xF1, "n"}, {0xD1, "N"}, {0xE7, "c"}, {0xC7, "C"},
};

static int ascii_tap(enum layout layout, char c, struct key_press *out)
{
	const struct ascii_entry *t = layout == LAYOUT_ES ? es_ascii : us_ascii;

	if (c >= 'a' && c <= 'z') {
		*out = (struct key_press){0, (uint8_t)(K_A + (c - 'a'))};
		return 1;
	}
	if (c >= 'A' && c <= 'Z') {
		*out = (struct key_press){S, (uint8_t)(K_A + (c - 'A'))};
		return 1;
	}
	if (c >= '1' && c <= '9') {
		*out = (struct key_press){0, (uint8_t)(K_1 + (c - '1'))};
		return 1;
	}
	if (c == '0') {
		*out = (struct key_press){0, K_0};
		return 1;
	}
	if (c == '\n') {
		*out = (struct key_press){0, K_ENTER};
		return 1;
	}
	if (c == '\t') {
		*out = (struct key_press){0, K_TAB};
		return 1;
	}
	if (c >= 0x20 && c <= 0x7E && t[c - 32].key != 0) {
		*out = (struct key_press){t[c - 32].mod, t[c - 32].key};
		return 1;
	}
	return 0;
}

static void push(struct key_seq *out, struct key_press k)
{
	out->k[out->n++] = k;
}

/* Types ascii on the layout; false if any character has no key. */
static int type_ascii(enum layout layout, const char *s, struct key_seq *out)
{
	for (; *s; s++) {
		struct key_press k;

		if (out->n == KEY_SEQ_MAX || !ascii_tap(layout, *s, &k)) {
			return 0;
		}
		push(out, k);
	}
	return 1;
}

enum map_result keymap_map(enum layout layout, uint32_t cp, struct key_seq *out)
{
	struct key_press k;

	out->n = 0;

	if (cp < 0x80) {
		if (ascii_tap(layout, (char)cp, &k)) {
			push(out, k);
			return MAP_EXACT;
		}
		/* ES types ^ and ` as dead key + space. */
		if (layout == LAYOUT_ES && (cp == '^' || cp == '`')) {
			push(out, es_dead[cp == '^' ? CIRCUMFLEX : GRAVE]);
			push(out, (struct key_press){0, K_SPACE});
			return MAP_EXACT;
		}
		return MAP_DROPPED;
	}

	if (layout == LAYOUT_ES) {
		for (size_t i = 0; i < sizeof(es_extra) / sizeof(es_extra[0]); i++) {
			if (es_extra[i].cp == cp) {
				push(out, es_extra[i].k);
				return MAP_EXACT;
			}
		}
	}

	if (layout == LAYOUT_US_MAC) {
		for (size_t i = 0; i < sizeof(mac_extra) / sizeof(mac_extra[0]); i++) {
			if (mac_extra[i].cp == cp) {
				for (uint8_t j = 0; j < mac_extra[i].n; j++) {
					push(out, mac_extra[i].k[j]);
				}
				return MAP_EXACT;
			}
		}
	}

	for (size_t i = 0; i < sizeof(accented) / sizeof(accented[0]); i++) {
		if (accented[i].cp != cp) {
			continue;
		}
		ascii_tap(layout, accented[i].base, &k);
		if (layout == LAYOUT_US_MAC) {
			push(out, mac_dead[accented[i].accent]);
			push(out, k);
			return MAP_EXACT;
		}
		if (layout == LAYOUT_ES) {
			push(out, es_dead[accented[i].accent]);
			push(out, k);
			return MAP_EXACT;
		}
		push(out, k);
		return MAP_SUBSTITUTED;
	}

	for (size_t i = 0; i < sizeof(substitutes) / sizeof(substitutes[0]); i++) {
		if (substitutes[i].cp == cp && type_ascii(layout, substitutes[i].ascii, out)) {
			return MAP_SUBSTITUTED;
		}
	}

	out->n = 0;
	return MAP_DROPPED;
}

size_t utf8_next(const uint8_t *s, size_t len, uint32_t *cp)
{
	static const uint32_t min_for_len[] = {0, 0, 0x80, 0x800, 0x10000};
	size_t n;
	uint32_t c;

	if (len == 0) {
		*cp = 0xFFFD;
		return 0;
	}
	if (s[0] < 0x80) {
		*cp = s[0];
		return 1;
	} else if ((s[0] & 0xE0) == 0xC0) {
		n = 2;
		c = s[0] & 0x1F;
	} else if ((s[0] & 0xF0) == 0xE0) {
		n = 3;
		c = s[0] & 0x0F;
	} else if ((s[0] & 0xF8) == 0xF0) {
		n = 4;
		c = s[0] & 0x07;
	} else {
		*cp = 0xFFFD;
		return 1;
	}
	if (len < n) {
		*cp = 0xFFFD;
		return 1;
	}
	for (size_t i = 1; i < n; i++) {
		if ((s[i] & 0xC0) != 0x80) {
			*cp = 0xFFFD;
			return 1;
		}
		c = (c << 6) | (s[i] & 0x3F);
	}
	if (c < min_for_len[n] || c > 0x10FFFF || (c >= 0xD800 && c <= 0xDFFF)) {
		*cp = 0xFFFD;
		return 1;
	}
	*cp = c;
	return n;
}
