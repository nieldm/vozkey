#include "media.h"

bool media_parse(const uint8_t *p, size_t len, uint8_t *target, uint16_t *usage)
{
	if (len != 3) {
		return false;
	}
	uint16_t u = (uint16_t)(p[1] | (p[2] << 8));

	if (u == 0 || u > MEDIA_USAGE_MAX) {
		return false;
	}
	*target = p[0];
	*usage = u;
	return true;
}

void media_report(uint16_t usage, uint8_t report[MEDIA_REPORT_LEN])
{
	report[0] = (uint8_t)(usage & 0xFF);
	report[1] = (uint8_t)(usage >> 8);
}
