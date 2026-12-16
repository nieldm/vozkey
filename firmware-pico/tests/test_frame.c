#include <stdio.h>
#include <string.h>

#include "../src/frame.h"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); failures++; } } while (0)

static int feed_all(frame_decoder_t *d, const uint8_t *buf, size_t n, frame_t *last) {
    int count = 0;
    for (size_t i = 0; i < n; i++) {
        const frame_t *f = frame_decoder_feed(d, buf[i]);
        if (f) { count++; if (last) *last = *f; }
    }
    return count;
}

static void test_crc_vector(void) {
    CHECK(frame_crc8((const uint8_t *)"123456789", 9) == 0xF4);
}

static const uint8_t report[8] = {0x02, 0, 0x04, 0, 0, 0, 0, 0};

static void test_roundtrip(void) {
    uint8_t buf[FRAME_MAX_SIZE];
    size_t n = frame_encode(FRAME_HID_OUT, report, 8, buf);
    CHECK(n == 12 && buf[0] == 0xA5 && buf[1] == 0x10 && buf[2] == 8);
    frame_decoder_t d; frame_decoder_init(&d);
    frame_t f;
    CHECK(feed_all(&d, buf, n, &f) == 1);
    CHECK(f.type == FRAME_HID_OUT && f.len == 8 && memcmp(f.data, report, 8) == 0);
}

static void test_empty_ping(void) {
    uint8_t buf[FRAME_MAX_SIZE];
    size_t n = frame_encode(FRAME_PING, NULL, 0, buf);
    CHECK(n == 4);
    frame_decoder_t d; frame_decoder_init(&d);
    frame_t f;
    CHECK(feed_all(&d, buf, n, &f) == 1 && f.type == FRAME_PING && f.len == 0);
}

static void test_bad_crc_then_recover(void) {
    uint8_t buf[2 * FRAME_MAX_SIZE];
    size_t n = frame_encode(FRAME_HID_OUT, report, 8, buf);
    buf[n - 1] ^= 0xFF;
    size_t m = frame_encode(FRAME_PING, NULL, 0, buf + n);
    frame_decoder_t d; frame_decoder_init(&d);
    frame_t f;
    CHECK(feed_all(&d, buf, n, NULL) == 0);
    CHECK(feed_all(&d, buf + n, m, &f) == 1 && f.type == FRAME_PING);
}

static void test_split_bytes(void) {
    uint8_t buf[FRAME_MAX_SIZE];
    size_t n = frame_encode(FRAME_STATE, (const uint8_t[]){1}, 1, buf);
    frame_decoder_t d; frame_decoder_init(&d);
    frame_t f;
    CHECK(feed_all(&d, buf, 3, NULL) == 0);
    CHECK(feed_all(&d, buf + 3, n - 3, &f) == 1 && f.type == FRAME_STATE && f.data[0] == 1);
}

static void test_garbage_before_sync(void) {
    uint8_t buf[32] = {0x00, 0xFF, 0x13, 0x37};
    size_t n = frame_encode(FRAME_HID_OUT, report, 8, buf + 4);
    frame_decoder_t d; frame_decoder_init(&d);
    frame_t f;
    CHECK(feed_all(&d, buf, n + 4, &f) == 1 && memcmp(f.data, report, 8) == 0);
}

static void test_max_length(void) {
    uint8_t data[FRAME_MAX_DATA], buf[FRAME_MAX_SIZE];
    for (int i = 0; i < FRAME_MAX_DATA; i++) data[i] = (uint8_t)(i ^ 0xA5);
    size_t n = frame_encode(0x7E, data, FRAME_MAX_DATA, buf);
    CHECK(n == FRAME_MAX_SIZE);
    frame_decoder_t d; frame_decoder_init(&d);
    frame_t f;
    CHECK(feed_all(&d, buf, n, &f) == 1 && f.len == 255 && memcmp(f.data, data, 255) == 0);
}

int main(void) {
    test_crc_vector();
    test_roundtrip();
    test_empty_ping();
    test_bad_crc_then_recover();
    test_split_bytes();
    test_garbage_before_sync();
    test_max_length();
    if (failures) { printf("%d failure(s)\n", failures); return 1; }
    printf("frame tests: all passed\n");
    return 0;
}
