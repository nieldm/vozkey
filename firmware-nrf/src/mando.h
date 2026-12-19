/* The Mando: the gamepad a target sees next to the keyboard (GLOSSARY.md, docs/protocol.md MANDO).
 * Pure data, free of Zephyr for host tests.
 */
#ifndef VOZKEY_MANDO_H
#define VOZKEY_MANDO_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* Buttons (16 bits, little-endian), hat, left X/Y (X, Y), left and right trigger (Z, Rz),
 * right X/Y (Rx, Ry): the axes Windows draws as two sticks and two triggers. */
#define MANDO_REPORT_LEN 9
#define MANDO_HAT_CENTERED 8
#define MANDO_AXIS_CENTER 0x80

/* Fills the report every target sees when nothing is held. */
void mando_neutral(uint8_t report[MANDO_REPORT_LEN]);

/* Parses MANDO after its type byte: a slot below `slot_count` or `usb_id`, then the report.
 * False for a bad target, length or hat. */
bool mando_parse(const uint8_t *p, size_t len, uint8_t slot_count, uint8_t usb_id, uint8_t *slot,
		 uint8_t report[MANDO_REPORT_LEN]);

#endif
