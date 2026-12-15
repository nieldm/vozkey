/* Opening the USB console at 1200 baud reboots into the UF2 bootloader (NICENANO),
 * so scripts/flash-nrf.sh never needs a manual double reset. 0x57 is the Adafruit
 * bootloader's "enter UF2" magic in GPREGRET.
 */
#include <zephyr/drivers/uart.h>
#include <zephyr/kernel.h>
#include <zephyr/sys/reboot.h>
#include <hal/nrf_power.h>

#define DFU_MAGIC_UF2_RESET 0x57
#define DFU_TOUCH_BAUD 1200

static void dfu_touch_thread(void *a, void *b, void *c)
{
	const struct device *con = DEVICE_DT_GET(DT_CHOSEN(zephyr_console));

	for (;;) {
		uint32_t baud = 0;

		if (uart_line_ctrl_get(con, UART_LINE_CTRL_BAUD_RATE, &baud) == 0 &&
		    baud == DFU_TOUCH_BAUD) {
			nrf_power_gpregret_set(NRF_POWER, 0, DFU_MAGIC_UF2_RESET);
			sys_reboot(SYS_REBOOT_WARM);
		}
		k_msleep(200);
	}
}
K_THREAD_DEFINE(dfu_touch_tid, 512, dfu_touch_thread, NULL, NULL, NULL, 14, 0, 0);
