#include "../src/client_frame.h"

#include <assert.h>
#include <stdio.h>
#include <string.h>

static size_t feed(struct client_rx *rx, const uint8_t *b, size_t n)
{
	size_t got = 0;
	for (size_t i = 0; i < n; i++) {
		size_t r = client_rx_feed(rx, b[i]);
		if (r) {
			got = r;
		}
	}
	return got;
}

int main(void)
{
	struct client_rx rx = {0};
	uint8_t out[CLIENT_PAYLOAD_MAX + 2];
	const uint8_t ptt[] = {0x01, 0x01};

	/* round trip */
	size_t n = client_frame(out, sizeof(out), ptt, sizeof(ptt));
	assert(n == 4 && out[0] == CLIENT_SYNC && out[1] == 2);
	assert(feed(&rx, out, n) == 2 && memcmp(rx.buf, ptt, 2) == 0);

	/* garbage before the frame is skipped */
	const uint8_t noisy[] = {0x00, 0x13, 0x56, 0x00, 0x56, 0x02, 0x01, 0x00};
	assert(feed(&rx, noisy, sizeof(noisy)) == 2 && rx.buf[0] == 0x01 && rx.buf[1] == 0x00);

	/* a too long length resyncs */
	const uint8_t bad[] = {0x56, 0xFF, 0x56, 0x01, 0x02};
	assert(feed(&rx, bad, sizeof(bad)) == 1 && rx.buf[0] == 0x02);

	/* the largest payload fits, one more does not */
	uint8_t big[CLIENT_PAYLOAD_MAX + 1] = {0};
	assert(client_frame(out, sizeof(out), big, CLIENT_PAYLOAD_MAX) == CLIENT_PAYLOAD_MAX + 2);
	assert(client_frame(out, sizeof(out), big, CLIENT_PAYLOAD_MAX + 1) == 0);
	assert(client_frame(out, sizeof(out), big, 0) == 0);
	assert(feed(&rx, out, CLIENT_PAYLOAD_MAX + 2) == CLIENT_PAYLOAD_MAX);

	puts("client_frame ok");
	return 0;
}
