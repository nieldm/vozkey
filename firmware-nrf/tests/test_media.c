#include <assert.h>
#include <stdio.h>

#include "../src/media.h"

int main(void)
{
	uint8_t target = 0;
	uint16_t usage = 0;
	uint8_t r[MEDIA_REPORT_LEN];

	const uint8_t eject[] = {0xFE, 0xB8, 0x00};
	assert(media_parse(eject, sizeof(eject), &target, &usage));
	assert(target == 0xFE && usage == MEDIA_EJECT);

	const uint8_t zero[] = {0xFF, 0, 0};
	assert(!media_parse(zero, sizeof(zero), &target, &usage));
	const uint8_t big[] = {0, 0x00, 0x04};
	assert(!media_parse(big, sizeof(big), &target, &usage));
	assert(!media_parse(eject, 2, &target, &usage));

	media_report(MEDIA_VOLUME_UP, r);
	assert(r[0] == 0xE9 && r[1] == 0);
	media_report(0, r);
	assert(r[0] == 0 && r[1] == 0);

	puts("media ok");
	return 0;
}
