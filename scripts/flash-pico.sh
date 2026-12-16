#!/bin/sh
# Copies the Pico W firmware to a board in BOOTSEL mode (RPI-RP2 drive).
set -eu
uf2="$(cd "$(dirname "$0")/.." && pwd)/firmware-pico/build/vozkey_pico.uf2"
vol="${1:-/Volumes/RPI-RP2}"
[ -f "$uf2" ] || { echo "Falta $uf2: compila primero (ver firmware-pico/README.md)" >&2; exit 1; }
[ -d "$vol" ] || { echo "No encuentro $vol: conecta la Pico W con BOOTSEL pulsado" >&2; exit 1; }
cp "$uf2" "$vol/"
echo "Copiado $uf2 a $vol"
