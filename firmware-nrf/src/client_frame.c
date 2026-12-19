#include "client_frame.h"

#include <string.h>

size_t client_rx_feed(struct client_rx *rx, uint8_t b)
{
	switch (rx->state) {
	case 0:
		if (b == CLIENT_SYNC) {
			rx->state = 1;
		}
		return 0;
	case 1:
		if (b == 0 || b > CLIENT_PAYLOAD_MAX) {
			rx->state = b == CLIENT_SYNC ? 1 : 0;
			return 0;
		}
		rx->len = b;
		rx->n = 0;
		rx->state = 2;
		return 0;
	default:
		rx->buf[rx->n++] = b;
		if (rx->n < rx->len) {
			return 0;
		}
		rx->state = 0;
		return rx->len;
	}
}

size_t client_frame(uint8_t *out, size_t cap, const uint8_t *p, size_t len)
{
	if (len == 0 || len > CLIENT_PAYLOAD_MAX || cap < len + 2) {
		return 0;
	}
	out[0] = CLIENT_SYNC;
	out[1] = (uint8_t)len;
	memcpy(&out[2], p, len);
	return len + 2;
}
