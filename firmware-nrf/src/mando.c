#include "mando.h"

#include <string.h>

void mando_neutral(uint8_t report[MANDO_REPORT_LEN])
{
	report[0] = 0;
	report[1] = 0;
	report[2] = MANDO_HAT_CENTERED;
	report[3] = MANDO_AXIS_CENTER;
	report[4] = MANDO_AXIS_CENTER;
	report[5] = 0;
	report[6] = 0;
	report[7] = MANDO_AXIS_CENTER;
	report[8] = MANDO_AXIS_CENTER;
}

bool mando_parse(const uint8_t *p, size_t len, uint8_t slot_count, uint8_t usb_id, uint8_t *slot,
		 uint8_t report[MANDO_REPORT_LEN])
{
	if (len != 1 + MANDO_REPORT_LEN || (p[0] >= slot_count && p[0] != usb_id) || p[3] > MANDO_HAT_CENTERED) {
		return false;
	}
	*slot = p[0];
	memcpy(report, &p[1], MANDO_REPORT_LEN);
	return true;
}
