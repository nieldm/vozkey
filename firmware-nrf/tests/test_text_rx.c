#include "../src/text_rx.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

#define PUSH(rx, seq, s) text_rx_push(rx, seq, (const uint8_t *)(s), strlen(s))

static void expect_msg(struct text_rx *rx, const char *want)
{
	assert(rx->len == strlen(want));
	assert(memcmp(rx->buf, want, rx->len) == 0);
}

int main(void)
{
	struct text_rx rx;

	text_rx_init(&rx);
	assert(PUSH(&rx, 0 | TEXT_SEQ_LAST, "hola") == TEXT_RX_COMPLETE);
	expect_msg(&rx, "hola");

	/* Three chunks, UTF-8 split only at character boundaries by the sender. */
	assert(PUSH(&rx, 0, "¿Qué ") == TEXT_RX_PARTIAL);
	assert(PUSH(&rx, 1, "tal, ") == TEXT_RX_PARTIAL);
	assert(PUSH(&rx, 2 | TEXT_SEQ_LAST, "señor?") == TEXT_RX_COMPLETE);
	expect_msg(&rx, "¿Qué tal, señor?");
	assert(rx.dropped == 0);

	/* Skipped chunk drops the message; the following chunk is orphaned too. */
	assert(PUSH(&rx, 0, "a") == TEXT_RX_PARTIAL);
	assert(PUSH(&rx, 2, "c") == TEXT_RX_DROPPED);
	assert(PUSH(&rx, 3 | TEXT_SEQ_LAST, "d") == TEXT_RX_DROPPED);
	assert(rx.dropped == 2);

	/* Duplicate chunk drops. */
	assert(PUSH(&rx, 0, "a") == TEXT_RX_PARTIAL);
	assert(PUSH(&rx, 0 + 1, "b") == TEXT_RX_PARTIAL);
	assert(PUSH(&rx, 1, "b") == TEXT_RX_DROPPED);

	/* seq 0 restarts a half-received message without counting a drop. */
	uint8_t before = rx.dropped;
	assert(PUSH(&rx, 0, "viejo") == TEXT_RX_PARTIAL);
	assert(PUSH(&rx, 0 | TEXT_SEQ_LAST, "nuevo") == TEXT_RX_COMPLETE);
	expect_msg(&rx, "nuevo");
	assert(rx.dropped == before);

	/* Overflow drops. */
	static char big[TEXT_RX_MAX + 1];
	memset(big, 'x', TEXT_RX_MAX);
	assert(PUSH(&rx, 0, big) == TEXT_RX_PARTIAL);
	assert(PUSH(&rx, 1 | TEXT_SEQ_LAST, "y") == TEXT_RX_DROPPED);

	/* seq wraps 127 -> 0 is a new message, so 128 chunks max; chunk 127 then last is fine. */
	text_rx_init(&rx);
	assert(PUSH(&rx, 0, "") == TEXT_RX_PARTIAL);
	for (int i = 1; i < 127; i++) {
		assert(PUSH(&rx, i, "") == TEXT_RX_PARTIAL);
	}
	assert(PUSH(&rx, 127 | TEXT_SEQ_LAST, "z") == TEXT_RX_COMPLETE);

	/* Saturation. */
	text_rx_init(&rx);
	for (int i = 0; i < 300; i++) {
		PUSH(&rx, 5, "q");
	}
	assert(rx.dropped == 255);

	puts("text_rx: ok");
	return 0;
}
