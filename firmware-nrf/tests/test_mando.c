#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "../src/mando.h"

int main(void)
{
	uint8_t r[MANDO_REPORT_LEN];
	uint8_t slot = 0xAA;

	mando_neutral(r);
	const uint8_t neutral[] = {0, 0, 8, 0x80, 0x80, 0, 0, 0x80, 0x80};
	assert(memcmp(r, neutral, sizeof(neutral)) == 0);

	const uint8_t ok[] = {2, 0x01, 0x80, 0, 0x80, 0x80, 0x80, 0x80, 0, 0};
	assert(mando_parse(ok, sizeof(ok), 4, 0xFE, &slot, r));
	assert(slot == 2 && r[0] == 0x01 && r[1] == 0x80 && r[2] == 0);

	const uint8_t bad_slot[] = {4, 0, 0, 8, 0x80, 0x80, 0x80, 0x80, 0, 0};
	assert(!mando_parse(bad_slot, sizeof(bad_slot), 4, 0xFE, &slot, r));
	const uint8_t broadcast[] = {0xFF, 0, 0, 8, 0x80, 0x80, 0x80, 0x80, 0, 0};
	assert(!mando_parse(broadcast, sizeof(broadcast), 4, 0xFE, &slot, r));
	const uint8_t bad_hat[] = {0, 0, 0, 9, 0x80, 0x80, 0x80, 0x80, 0, 0};
	assert(!mando_parse(bad_hat, sizeof(bad_hat), 4, 0xFE, &slot, r));
	assert(!mando_parse(ok, sizeof(ok) - 1, 4, 0xFE, &slot, r));

	const uint8_t usb[] = {0xFE, 0, 0, 8, 0x80, 0x80, 0, 0, 0x80, 0x80};
	assert(mando_parse(usb, sizeof(usb), 4, 0xFE, &slot, r) && slot == 0xFE);

	puts("mando ok");
	return 0;
}
