/* Reassembles TEXT chunks per docs/protocol.md. Pure C, no Zephyr, so the host tests build it. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define TEXT_RX_MAX 1024
#define TEXT_SEQ_LAST 0x80
#define TEXT_SEQ_MASK 0x7F

enum text_rx_result {
	TEXT_RX_PARTIAL,  /* chunk stored, waiting for more */
	TEXT_RX_COMPLETE, /* rx->buf[0..len) holds the whole message */
	TEXT_RX_DROPPED,  /* out of order or too long: message discarded */
};

struct text_rx {
	uint8_t buf[TEXT_RX_MAX];
	size_t len;
	uint8_t next_seq;
	bool active;
	uint8_t dropped; /* saturates at 255 */
};

void text_rx_init(struct text_rx *rx);
enum text_rx_result text_rx_push(struct text_rx *rx, uint8_t seq, const uint8_t *data, size_t len);
