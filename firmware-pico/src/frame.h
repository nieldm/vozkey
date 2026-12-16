#ifndef VOZKEY_FRAME_H
#define VOZKEY_FRAME_H

#include <stddef.h>
#include <stdint.h>

#define FRAME_SYNC 0xA5
#define FRAME_MAX_DATA 255
#define FRAME_MAX_SIZE (FRAME_MAX_DATA + 4)

enum {
    FRAME_HID_OUT = 0x10,
    FRAME_KBD_IN = 0x20,
    FRAME_STATE = 0x21,
    FRAME_PING = 0x22,
};

typedef struct {
    uint8_t type;
    uint8_t len;
    uint8_t data[FRAME_MAX_DATA];
} frame_t;

typedef struct {
    uint8_t state;
    uint8_t pos;
    frame_t frame;
} frame_decoder_t;

uint8_t frame_crc8(const uint8_t *buf, size_t n);

/* Writes the frame into out (at least FRAME_MAX_SIZE bytes) and returns its size. */
size_t frame_encode(uint8_t type, const uint8_t *data, uint8_t len, uint8_t *out);

void frame_decoder_init(frame_decoder_t *d);

/* Feeds one byte. Returns the decoded frame when this byte completes a valid one, else NULL.
 * A frame with a bad CRC is dropped and the decoder looks for the next 0xA5. */
const frame_t *frame_decoder_feed(frame_decoder_t *d, uint8_t byte);

#endif
