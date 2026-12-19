/* After a crash the USB console cannot flush, and the UF2 bootloader reuses RAM on
 * every reset, so the cause is written to the last page of the Application
 * partition (unused by the image) and printed on the next boot. A hardware watchdog turns
 * an interrupt-locked hang into a reboot that this also reports.
 */
#include <zephyr/fatal.h>
#include <zephyr/kernel.h>
#include <zephyr/logging/log.h>
#include <zephyr/sys/reboot.h>
#include <zephyr/drivers/watchdog.h>
#include <hal/nrf_power.h>
#include <hal/nrf_nvmc.h>
#include <string.h>

LOG_MODULE_REGISTER(crash, LOG_LEVEL_INF);

#define CRASH_MAGIC 0xC0FFEE42U

struct crash_info {
	uint32_t magic;
	uint32_t reason;
	uint32_t pc;
	uint32_t lr;
	uint32_t line;
	char thread[16];
	char file[48];
};

/* Last 4 KiB page of the Application partition (0x26000 + 0xC6000). */
#define CRASH_PAGE 0xEB000U

static struct crash_info crash;

static void crash_page_write(const struct crash_info *c)
{
	const uint32_t *w = (const uint32_t *)c;

	nrf_nvmc_mode_set(NRF_NVMC, NRF_NVMC_MODE_ERASE);
	nrf_nvmc_page_erase_start(NRF_NVMC, CRASH_PAGE);
	while (!nrf_nvmc_ready_check(NRF_NVMC)) {
	}
	nrf_nvmc_mode_set(NRF_NVMC, NRF_NVMC_MODE_WRITE);
	for (size_t i = 0; c && i < sizeof(*c) / 4; i++) {
		*(volatile uint32_t *)(CRASH_PAGE + 4 * i) = w[i];
		while (!nrf_nvmc_ready_check(NRF_NVMC)) {
		}
	}
	nrf_nvmc_mode_set(NRF_NVMC, NRF_NVMC_MODE_READONLY);
}

void assert_post_action(const char *file, unsigned int line)
{
	crash.line = line;
	strncpy(crash.file, file ? file : "?", sizeof(crash.file) - 1);
	k_panic();
}

void k_sys_fatal_error_handler(unsigned int reason, const struct arch_esf *esf)
{
	const char *name = k_thread_name_get(k_current_get());

	crash.magic = CRASH_MAGIC;
	crash.reason = reason;
	crash.pc = esf ? esf->basic.pc : 0;
	crash.lr = esf ? esf->basic.lr : 0;
	strncpy(crash.thread, name ? name : "?", sizeof(crash.thread) - 1);
	crash_page_write(&crash);
	sys_reboot(SYS_REBOOT_WARM);
}

static const struct device *wdt = DEVICE_DT_GET(DT_NODELABEL(wdt0));
static int wdt_channel;

static void wdt_feed_thread(void *a, void *b, void *c)
{
	for (;;) {
		wdt_feed(wdt, wdt_channel);
		k_sleep(K_SECONDS(1));
	}
}
/* Lowest priority: if anything starves it for 8 s, the board reboots. */
K_THREAD_DEFINE(wdt_tid, 512, wdt_feed_thread, NULL, NULL, NULL, K_LOWEST_APPLICATION_THREAD_PRIO, 0, 1000);

/* The boot lines go out before the host opens the console; say them again once it can listen. */
static uint32_t boot_resetreas;
static struct crash_info boot_crash;

static void report_again_fn(struct k_work *w)
{
	bool crashed = boot_crash.magic == CRASH_MAGIC;

	if (!crashed && !(boot_resetreas & POWER_RESETREAS_DOG_Msk)) {
		return;
	}
	LOG_INF("reset reason 0x%08x%s (again)", boot_resetreas,
		(boot_resetreas & POWER_RESETREAS_DOG_Msk) ? " (WATCHDOG: hang)" : "");
	if (crashed) {
		LOG_ERR("CRASH reason %u thread %.16s pc 0x%08x lr 0x%08x assert %.48s:%u (again)",
			boot_crash.reason, boot_crash.thread, boot_crash.pc, boot_crash.lr,
			boot_crash.line ? boot_crash.file : "-", boot_crash.line);
	}
	k_work_schedule(k_work_delayable_from_work(w), K_SECONDS(20)); /* the console drops lines; keep saying it */
}
static K_WORK_DELAYABLE_DEFINE(report_again, report_again_fn);

void crash_report_boot(void)
{
	uint32_t resetreas = NRF_POWER->RESETREAS;

	boot_resetreas = resetreas;
	memcpy(&boot_crash, (const void *)CRASH_PAGE, sizeof(boot_crash));
	k_work_schedule(&report_again, K_SECONDS(15));

	NRF_POWER->RESETREAS = resetreas;
	LOG_INF("reset reason 0x%08x%s", resetreas, (resetreas & POWER_RESETREAS_DOG_Msk) ? " (WATCHDOG: hang)" : "");

	const struct crash_info *saved = (const struct crash_info *)CRASH_PAGE;

	if (saved->magic == CRASH_MAGIC) {
		LOG_ERR("CRASH reason %u thread %.16s pc 0x%08x lr 0x%08x assert %.48s:%u",
			saved->reason, saved->thread, saved->pc, saved->lr,
			saved->line ? saved->file : "-", saved->line);
		k_msleep(3000); /* let the console flush before erasing */
		crash_page_write(NULL);
	}

	struct wdt_timeout_cfg cfg = {.window = {.max = 8000}, .flags = WDT_FLAG_RESET_SOC};
	wdt_channel = wdt_install_timeout(wdt, &cfg);
	if (wdt_channel >= 0) {
		wdt_setup(wdt, WDT_OPT_PAUSE_HALTED_BY_DBG);
	} else {
		LOG_WRN("watchdog not installed (%d)", wdt_channel);
	}
}
