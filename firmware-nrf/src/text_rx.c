#include "text_rx.h"
#include <string.h>

void text_rx_init(struct text_rx *rx)
{
	memset(rx, 0, sizeof(*rx));
}

static enum text_rx_result drop(struct text_rx *rx)
{
	rx->active = false;
	rx->len = 0;
	if (rx->dropped < UINT8_MAX) {
		rx->dropped++;
	}
	return TEXT_RX_DROPPED;
}

enum text_rx_result text_rx_push(struct text_rx *rx, uint8_t seq, const uint8_t *data, size_t len)
{
	uint8_t n = seq & TEXT_SEQ_MASK;

	if (n == 0) {
		/* A new message always starts at 0 and discards a half-received one. */
		rx->active = true;
		rx->len = 0;
	} else if (!rx->active || n != rx->next_seq) {
		return drop(rx);
	}

	if (rx->len + len > TEXT_RX_MAX) {
		return drop(rx);
	}

	memcpy(&rx->buf[rx->len], data, len);
	rx->len += len;
	rx->next_seq = (n + 1) & TEXT_SEQ_MASK;

	if (seq & TEXT_SEQ_LAST) {
		rx->active = false;
		return TEXT_RX_COMPLETE;
	}
	return TEXT_RX_PARTIAL;
}
