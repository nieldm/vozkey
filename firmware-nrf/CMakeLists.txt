cmake_minimum_required(VERSION 3.28.0)
set(BOARD promicro_nrf52840/nrf52840/uf2)
find_package(Zephyr REQUIRED HINTS $ENV{ZEPHYR_BASE})
project(vozkey)

target_sources(app PRIVATE src/main.c src/text_rx.c src/keymap.c src/dfu_touch.c src/crash_report.c src/targets.c src/mando.c src/media.c src/usb.c src/client.c src/client_frame.c)
