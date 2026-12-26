/* Media keys: a Consumer Control usage the board presses and releases on a target (docs/protocol.md
 * MEDIA). Pure data, free of Zephyr for host tests.
 */
#ifndef VOZKEY_MEDIA_H
#define VOZKEY_MEDIA_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define MEDIA_REPORT_LEN 2
/* The highest usage the report map declares. */
#define MEDIA_USAGE_MAX 0x03FF

#define MEDIA_EJECT 0x00B8 /* iOS shows or hides the on-screen keyboard */
#define MEDIA_PLAY_PAUSE 0x00CD
#define MEDIA_NEXT 0x00B5
#define MEDIA_PREVIOUS 0x00B6
#define MEDIA_MUTE 0x00E2
#define MEDIA_VOLUME_UP 0x00E9
#define MEDIA_VOLUME_DOWN 0x00EA

/* Parses MEDIA after its type byte: the target, then the usage, little-endian. The target is
 * checked by the caller. False for a bad length or a usage of 0 or above MEDIA_USAGE_MAX. */
bool media_parse(const uint8_t *p, size_t len, uint8_t *target, uint16_t *usage);

/* The report for `usage`; 0 releases. */
void media_report(uint16_t usage, uint8_t report[MEDIA_REPORT_LEN]);

#endif
