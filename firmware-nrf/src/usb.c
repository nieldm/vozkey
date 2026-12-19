#include "usb.h"
#include "client.h"

#include <errno.h>
#include <string.h>

#include <zephyr/device.h>
#include <zephyr/drivers/usb/usb_buf.h>
#include <zephyr/kernel.h>
#include <zephyr/logging/log.h>
#include <zephyr/usb/class/usbd_hid.h>
#include <zephyr/usb/usbd.h>

LOG_MODULE_REGISTER(vk_usb, LOG_LEVEL_INF);

/* pid.codes test PID: fine for a personal device, not for one that is sold. */
#define VK_USB_VID 0x1209
#define VK_USB_PID 0x0001
#define VK_USB_REPORT_MAX 16

USBD_DEVICE_DEFINE(vk_usbd, DEVICE_DT_GET(DT_NODELABEL(zephyr_udc0)), VK_USB_VID, VK_USB_PID);
USBD_DESC_LANG_DEFINE(vk_lang);
USBD_DESC_MANUFACTURER_DEFINE(vk_mfr, "VozKey");
USBD_DESC_PRODUCT_DEFINE(vk_product, "VozKey");
USBD_DESC_CONFIG_DEFINE(vk_cfg_desc, "VozKey");
USBD_CONFIGURATION_DEFINE(vk_config, USB_SCD_REMOTE_WAKEUP, 100, &vk_cfg_desc);

static const struct device *hid = DEVICE_DT_GET(DT_NODELABEL(vk_hid));
static const struct device *hid_mando = DEVICE_DT_GET(DT_NODELABEL(vk_hid_mando));
static const struct vk_usb_cb *cbs;
static atomic_t hid_ready;
static atomic_t configured;
static atomic_t suspended;
static K_SEM_DEFINE(report_done, 0, 1);
static K_SEM_DEFINE(mando_done, 0, 1);
static K_MUTEX_DEFINE(send_lock);

static void changed(void)
{
	if (cbs && cbs->changed) {
		cbs->changed();
	}
}

static void iface_ready(const struct device *dev, const bool ready)
{
	atomic_set(&hid_ready, ready);
	LOG_INF("USB keyboard %s", ready ? "ready" : "gone");
	changed();
}

static int set_report(const struct device *dev, const uint8_t type, const uint8_t id,
		      const uint16_t len, const uint8_t *const buf)
{
	/* Output reports come with their ID first when the control pipe carries them. */
	if (type == HID_REPORT_TYPE_OUTPUT && len >= 2 && buf[0] == 1 && cbs && cbs->leds) {
		cbs->leds(buf[1]);
	}
	return 0;
}

static int get_report(const struct device *dev, const uint8_t type, const uint8_t id,
		      const uint16_t len, uint8_t *const buf)
{
	return -ENOTSUP;
}

static void report_sent(const struct device *dev, const uint8_t *const report)
{
	k_sem_give(dev == hid_mando ? &mando_done : &report_done);
}

static void mando_ready(const struct device *dev, const bool ready)
{
	LOG_INF("USB Mando %s", ready ? "ready" : "gone");
}

static const struct hid_device_ops hid_ops = {
	.iface_ready = iface_ready,
	.get_report = get_report,
	.set_report = set_report,
	.input_report_done = report_sent,
};

static const struct hid_device_ops mando_ops = {
	.iface_ready = mando_ready,
	.get_report = get_report,
	.input_report_done = report_sent,
};

static void on_msg(struct usbd_context *const ctx, const struct usbd_msg *msg)
{
	switch (msg->type) {
	case USBD_MSG_VBUS_REMOVED:
		atomic_set(&configured, 0);
		vk_client_line_changed(NULL);
		changed();
		break;
	case USBD_MSG_CONFIGURATION:
		atomic_set(&configured, msg->status != 0);
		changed();
		break;
	case USBD_MSG_SUSPEND:
		atomic_set(&suspended, 1);
		changed();
		break;
	case USBD_MSG_CDC_ACM_CONTROL_LINE_STATE:
		vk_client_line_changed(msg->dev);
		break;
	case USBD_MSG_RESUME:
	case USBD_MSG_RESET:
		atomic_set(&suspended, 0);
		changed();
		break;
	default:
		break;
	}
}

int vk_usb_init(const uint8_t *kbd_map, size_t kbd_len, const uint8_t *mando_map, size_t mando_len,
		const struct vk_usb_cb *cb)
{
	int err;

	cbs = cb;
	if ((err = hid_device_register(hid, kbd_map, kbd_len, &hid_ops)) ||
	    (err = hid_device_register(hid_mando, mando_map, mando_len, &mando_ops))) {
		return err;
	}
	if ((err = usbd_add_descriptor(&vk_usbd, &vk_lang)) ||
	    (err = usbd_add_descriptor(&vk_usbd, &vk_mfr)) ||
	    (err = usbd_add_descriptor(&vk_usbd, &vk_product)) ||
	    (err = usbd_add_configuration(&vk_usbd, USBD_SPEED_FS, &vk_config)) ||
	    (err = usbd_register_all_classes(&vk_usbd, USBD_SPEED_FS, 1, NULL)) ||
	    (err = usbd_device_set_code_triple(&vk_usbd, USBD_SPEED_FS, USB_BCC_MISCELLANEOUS,
					       0x02, 0x01)) ||
	    (err = usbd_msg_register_cb(&vk_usbd, on_msg)) || (err = usbd_init(&vk_usbd))) {
		return err;
	}
	/* Enabled at boot, as Zephyr's own console did: this board never reports VBUS ready. */
	return usbd_enable(&vk_usbd);
}

bool vk_usb_mounted(void)
{
	return atomic_get(&configured) && atomic_get(&hid_ready);
}

bool vk_usb_ready(void)
{
	return vk_usb_mounted() && !atomic_get(&suspended);
}

bool vk_usb_wake(int timeout_ms)
{
	if (!vk_usb_mounted()) {
		return false;
	}
	if (atomic_get(&suspended) && usbd_wakeup_request(&vk_usbd) != 0) {
		LOG_WRN("USB host does not allow remote wakeup");
	}
	for (int t = 0; t < timeout_ms && !vk_usb_ready(); t += 50) {
		k_msleep(50);
	}
	return vk_usb_ready();
}

int vk_usb_send(uint8_t report_id, const uint8_t *data, size_t len)
{
	/* The HID class asserts that a report buffer meets the controller's alignment. */
	UDC_STATIC_BUF_DEFINE(kbd_buf, VK_USB_REPORT_MAX);
	UDC_STATIC_BUF_DEFINE(mando_buf, VK_USB_REPORT_MAX);
	bool mando = report_id == 2;
	uint8_t *buf = mando ? mando_buf : kbd_buf;
	struct k_sem *done = mando ? &mando_done : &report_done;

	if (!vk_usb_ready() || len + 1 > VK_USB_REPORT_MAX) {
		return -ENOTCONN;
	}
	/* The typing thread and the Mando work item may send at once; one buffer each. */
	k_mutex_lock(&send_lock, K_FOREVER);
	buf[0] = report_id;
	memcpy(&buf[1], data, len);
	k_sem_reset(done);
	int err = hid_device_submit_report(mando ? hid_mando : hid, len + 1, buf);
	k_mutex_unlock(&send_lock);
	if (err == 0 && k_sem_take(done, K_MSEC(100)) != 0) {
		err = -ETIMEDOUT;
	}
	return err;
}
