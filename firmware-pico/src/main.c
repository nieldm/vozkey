/* VozKey Pico W: USB HID keyboard fed by HID_OUT frames from the nice!nano over UART. */
#include <string.h>

#include "bsp/board_api.h"
#include "frame.h"
#include "hardware/uart.h"
#include "pico/stdlib.h"
#include "tusb.h"

#define LINK_UART uart0
#define LINK_TX_PIN 0
#define LINK_RX_PIN 1
#define LINK_BAUD 115200
#define PING_PERIOD_MS 1000
#define LINK_TIMEOUT_MS 3000

static uint8_t pending[8];
static bool has_pending;
static bool link_up;

static void send_frame(uint8_t type, const uint8_t *data, uint8_t len) {
    uint8_t buf[FRAME_MAX_SIZE];
    uart_write_blocking(LINK_UART, buf, frame_encode(type, data, len, buf));
}

static void queue_report(const uint8_t report[8]) {
    memcpy(pending, report, 8);
    has_pending = true;
}

static void flush_report(void) {
    if (!has_pending || !tud_mounted()) return;
    if (tud_suspended()) {
        tud_remote_wakeup();
        return;
    }
    if (!tud_hid_ready()) return;
    tud_hid_keyboard_report(0, pending[0], &pending[2]);
    has_pending = false;
}

static void release_all(void) {
    static const uint8_t empty[8] = {0};
    queue_report(empty);
}

int main(void) {
    board_init();
    tud_init(0);

    uart_init(LINK_UART, LINK_BAUD);
    gpio_set_function(LINK_TX_PIN, GPIO_FUNC_UART);
    gpio_set_function(LINK_RX_PIN, GPIO_FUNC_UART);
    uart_set_format(LINK_UART, 8, 1, UART_PARITY_NONE);

    frame_decoder_t dec;
    frame_decoder_init(&dec);
    int last_state = -1;
    absolute_time_t next_ping = get_absolute_time();
    absolute_time_t link_deadline = get_absolute_time();

    for (;;) {
        tud_task();

        while (uart_is_readable(LINK_UART)) {
            const frame_t *f = frame_decoder_feed(&dec, (uint8_t)uart_getc(LINK_UART));
            if (!f) continue;
            if (f->type == FRAME_PING) {
                link_up = true;
                link_deadline = make_timeout_time_ms(LINK_TIMEOUT_MS);
            } else if (f->type == FRAME_HID_OUT && f->len == 8) {
                queue_report(f->data);
            }
        }

        if (link_up && time_reached(link_deadline)) {
            link_up = false;
            release_all();
        }

        flush_report();

        int state = tud_mounted() ? 0x01 : 0x00;
        if (state != last_state) {
            uint8_t b = (uint8_t)state;
            send_frame(FRAME_STATE, &b, 1);
            last_state = state;
        }

        if (time_reached(next_ping)) {
            send_frame(FRAME_PING, NULL, 0);
            next_ping = make_timeout_time_ms(PING_PERIOD_MS);
        }
    }
}

void tud_hid_set_report_cb(uint8_t instance, uint8_t report_id, hid_report_type_t type, const uint8_t *buf,
                           uint16_t len) {
    (void)instance; (void)report_id; (void)type; (void)buf; (void)len;
}

uint16_t tud_hid_get_report_cb(uint8_t instance, uint8_t report_id, hid_report_type_t type, uint8_t *buf,
                               uint16_t len) {
    (void)instance; (void)report_id; (void)type; (void)buf; (void)len;
    return 0;
}
