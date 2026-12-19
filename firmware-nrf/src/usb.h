/* The board's own USB port: the log console and the USB target (docs/protocol.md, "Destino
 * USB"): the same keyboard and Mando reports as over Bluetooth.
 */
#ifndef VOZKEY_USB_H
#define VOZKEY_USB_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

struct vk_usb_cb {
	void (*leds)(uint8_t leds); /* the host's keyboard LEDs (Kana is push to talk) */
	void (*changed)(void);      /* mounted, unmounted, suspended or resumed */
};

/* Two HID interfaces: the keyboard (report 1) and the Mando (report 2). */
int vk_usb_init(const uint8_t *kbd_map, size_t kbd_len, const uint8_t *mando_map, size_t mando_len,
		const struct vk_usb_cb *cb);

/* The host has configured the keyboard and is awake. */
bool vk_usb_ready(void);

/* Plugged into a host that has configured the device, awake or asleep. */
bool vk_usb_mounted(void);

/* Asks a sleeping host to wake up. Returns once it is ready, or false after `timeout_ms`. */
bool vk_usb_wake(int timeout_ms);

/* Sends one input report with its report ID first, on the interface that carries that ID.
 * Blocks until the host takes it. */
int vk_usb_send(uint8_t report_id, const uint8_t *data, size_t len);

#endif
