/* Frames on the desktop client's USB serial port (docs/protocol.md, "Canal del cliente por
 * USB"): a sync byte, the payload length and the payload. Pure, so it is host tested.
 */
#ifndef VOZKEY_CLIENT_FRAME_H
#define VOZKEY_CLIENT_FRAME_H

#include <stddef.h>
#include <stdint.h>

#define CLIENT_SYNC 0x56 /* 'V' */
#define CLIENT_PAYLOAD_MAX 128

struct client_rx {
	uint8_t state; /* 0 waiting for sync, 1 waiting for length, 2 in payload */
	uint8_t len;
	uint8_t n;
	uint8_t buf[CLIENT_PAYLOAD_MAX];
};

/* Feeds one received byte. Returns the payload length once a whole frame is in `rx->buf`,
 * else 0. A length of 0 or over the maximum drops back to looking for the sync byte. */
size_t client_rx_feed(struct client_rx *rx, uint8_t b);

/* Writes the frame for `len` payload bytes into `out`. Returns its size, or 0 if it does not
 * fit or the payload is empty or too long. */
size_t client_frame(uint8_t *out, size_t cap, const uint8_t *p, size_t len);

#endif
