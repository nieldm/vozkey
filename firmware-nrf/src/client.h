/* The desktop client's channel on the board's USB port: a second CDC serial port that carries
 * the same messages as the `host` and `action` characteristics (docs/protocol.md).
 */
#ifndef VOZKEY_CLIENT_H
#define VOZKEY_CLIENT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

struct vk_client_cb {
	/* One `host` message from the client. Runs on the client thread, which may block. */
	void (*message)(const uint8_t *p, size_t len);
	/* The client opened or closed the port. */
	void (*open)(bool open);
};

int vk_client_init(const struct vk_client_cb *cb);

/* The client has the port open (DTR set). */
bool vk_client_open(void);

/* Sends one `action` message to the client. Dropped when the port is closed. */
void vk_client_send(const uint8_t *p, size_t len);

/* Called by the USB stack when a host changes the port's DTR. */
void vk_client_line_changed(const void *dev);

#endif
