#include "frame.h"

enum { S_SYNC, S_TYPE, S_LEN, S_DATA, S_CRC };

static uint8_t crc8_step(uint8_t crc, uint8_t b) {
    crc ^= b;
    for (int i = 0; i < 8; i++) crc = (crc & 0x80) ? (uint8_t)((crc << 1) ^ 0x07) : (uint8_t)(crc << 1);
    return crc;
}

uint8_t frame_crc8(const uint8_t *buf, size_t n) {
    uint8_t crc = 0;
    for (size_t i = 0; i < n; i++) crc = crc8_step(crc, buf[i]);
    return crc;
}

size_t frame_encode(uint8_t type, const uint8_t *data, uint8_t len, uint8_t *out) {
    out[0] = FRAME_SYNC;
    out[1] = type;
    out[2] = len;
    for (size_t i = 0; i < len; i++) out[3 + i] = data[i];
    out[3 + len] = frame_crc8(out + 1, (size_t)len + 2);
    return (size_t)len + 4;
}

void frame_decoder_init(frame_decoder_t *d) {
    d->state = S_SYNC;
    d->pos = 0;
}

const frame_t *frame_decoder_feed(frame_decoder_t *d, uint8_t b) {
    frame_t *f = &d->frame;
    switch (d->state) {
    case S_SYNC:
        if (b == FRAME_SYNC) d->state = S_TYPE;
        return NULL;
    case S_TYPE:
        f->type = b;
        d->state = S_LEN;
        return NULL;
    case S_LEN:
        f->len = b;
        d->pos = 0;
        d->state = b ? S_DATA : S_CRC;
        return NULL;
    case S_DATA:
        f->data[d->pos++] = b;
        if (d->pos == f->len) d->state = S_CRC;
        return NULL;
    default: {
        d->state = S_SYNC;
        uint8_t crc = crc8_step(crc8_step(0, f->type), f->len);
        for (size_t i = 0; i < f->len; i++) crc = crc8_step(crc, f->data[i]);
        return crc == b ? f : NULL;
    }
    }
}
