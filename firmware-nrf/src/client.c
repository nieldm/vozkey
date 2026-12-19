#include "client.h"
#include "client_frame.h"

#include <zephyr/device.h>
#include <zephyr/drivers/uart.h>
#include <zephyr/kernel.h>
#include <zephyr/logging/log.h>
#include <zephyr/sys/ring_buffer.h>

LOG_MODULE_REGISTER(vk_client, LOG_LEVEL_INF);

static const struct device *port = DEVICE_DT_GET(DT_NODELABEL(vk_client));
static const struct vk_client_cb *cbs;
static atomic_t is_open;
RING_BUF_DECLARE(rx_ring, 1024);
static K_SEM_DEFINE(rx_sem, 0, 1);
static K_MUTEX_DEFINE(tx_lock);

/* Reads only what the ring has room for. When it is full, input stops until the thread drains
 * it: the CDC FIFO fills and USB holds the client back, so no byte is lost. */
static void on_irq(const struct device *dev, void *user)
{
	uart_irq_update(dev);
	while (uart_irq_rx_ready(dev)) {
		uint8_t b[64];
		uint32_t room = MIN(ring_buf_space_get(&rx_ring), sizeof(b));

		if (room == 0) {
			uart_irq_rx_disable(dev);
			break;
		}
		int n = uart_fifo_read(dev, b, room);

		if (n <= 0) {
			break;
		}
		ring_buf_put(&rx_ring, b, n);
	}
	k_sem_give(&rx_sem);
}

static void rx_thread(void *a, void *b, void *c)
{
	static struct client_rx rx;

	for (;;) {
		uint8_t buf[64];
		uint32_t n;

		k_sem_take(&rx_sem, K_FOREVER);
		while ((n = ring_buf_get(&rx_ring, buf, sizeof(buf))) > 0) {
			for (uint32_t i = 0; i < n; i++) {
				size_t len = client_rx_feed(&rx, buf[i]);

				if (len && cbs && cbs->message) {
					cbs->message(rx.buf, len);
				}
			}
		}
		uart_irq_rx_enable(port);
	}
}
K_THREAD_DEFINE(vk_client_rx, 2048, rx_thread, NULL, NULL, NULL, 7, 0, 0);

int vk_client_init(const struct vk_client_cb *cb)
{
	if (!device_is_ready(port)) {
		return -ENODEV;
	}
	cbs = cb;
	uart_irq_callback_set(port, on_irq);
	uart_irq_rx_enable(port);
	return 0;
}

bool vk_client_open(void)
{
	return atomic_get(&is_open);
}

void vk_client_line_changed(const void *dev)
{
	uint32_t dtr = 0;

	if (dev != port) {
		return;
	}
	uart_line_ctrl_get(port, UART_LINE_CTRL_DTR, &dtr);
	if (atomic_set(&is_open, dtr != 0) != (dtr != 0)) {
		LOG_INF("client port %s", dtr ? "open" : "closed");
		if (cbs && cbs->open) {
			cbs->open(dtr != 0);
		}
	}
}

void vk_client_send(const uint8_t *p, size_t len)
{
	uint8_t f[CLIENT_PAYLOAD_MAX + 2];
	size_t n = client_frame(f, sizeof(f), p, len);

	if (!n || !vk_client_open()) {
		return;
	}
	k_mutex_lock(&tx_lock, K_FOREVER);
	for (size_t i = 0; i < n; i++) {
		uart_poll_out(port, f[i]);
	}
	k_mutex_unlock(&tx_lock);
}
