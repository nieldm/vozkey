cmake_minimum_required(VERSION 3.13)

set(PICO_BOARD pico_w CACHE STRING "Board")
include(pico_sdk_import.cmake)

project(vozkey_pico C CXX ASM)
set(CMAKE_C_STANDARD 11)
pico_sdk_init()

add_executable(vozkey_pico src/main.c src/frame.c src/usb_descriptors.c)
target_include_directories(vozkey_pico PRIVATE src)
target_link_libraries(vozkey_pico PRIVATE pico_stdlib hardware_uart tinyusb_device tinyusb_board)
target_compile_options(vozkey_pico PRIVATE -Wall -Werror)
pico_enable_stdio_usb(vozkey_pico 0)
pico_enable_stdio_uart(vozkey_pico 0)
pico_add_extra_outputs(vozkey_pico)
