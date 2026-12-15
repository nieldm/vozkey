#!/bin/sh
# Builds firmware-nrf and copies the UF2 to a nice!nano in bootloader mode (double reset).
# Usage: scripts/flash-nrf.sh   (needs ~/zephyrproject from PR1)
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
. "${ZEPHYR_WS:-$HOME/zephyrproject}/.venv/bin/activate"
(cd "${ZEPHYR_WS:-$HOME/zephyrproject}" && west build -s "$root/firmware-nrf" -d "$root/firmware-nrf/build")
# 1200-baud touch reboots a running VozKey firmware into the bootloader.
for port in /dev/cu.usbmodem*; do
	[ -e "$port" ] && stty -f "$port" 1200 2>/dev/null || true
done
echo "Esperando /Volumes/NICENANO (si no aparece en 10 s, doble reset)..."
while [ ! -d /Volumes/NICENANO ]; do sleep 1; done
sleep 1
# The bootloader resets as soon as the last block lands, so cp may report an error after success.
cp -X "$root/firmware-nrf/build/zephyr/zephyr.uf2" /Volumes/NICENANO/ || true
echo "Flasheado. Log: screen /dev/cu.usbmodem* 115200"
