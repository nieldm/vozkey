# firmware-nrf

Firmware Zephyr para la nice!nano v2 (placa `promicro_nrf52840/nrf52840/uf2`). Hace de teclado BLE para hasta 4 destinos y ofrece el servicio GATT `VozKey` para el iPhone. El protocolo está en [`../docs/protocol.md`](../docs/protocol.md).

## Compilar y grabar

Necesita un workspace de Zephyr en `~/zephyrproject`, con su `.venv` y el SDK.

```sh
scripts/flash-nrf.sh      # desde la raíz del repo: compila, reinicia al bootloader y copia el UF2
```

El script reinicia la placa al bootloader con un toque a 1200 baudios. Si `/Volumes/NICENANO` no aparece, haz doble reset.

Para solo compilar:

```sh
source ~/zephyrproject/.venv/bin/activate
export ZEPHYR_BASE=~/zephyrproject/zephyr
west build -d build .
```

## Tests en el host

```sh
tests/run.sh   # keymap (texto → teclas por distribución), tabla de destinos, reensamblado de trozos
```

## Log

La placa escribe el log por USB CDC (`/dev/cu.usbmodem*`, 115200). Después de un fallo, el siguiente arranque imprime el motivo, el hilo y el PC. Si algo bloquea la placa más de 8 s, el watchdog la reinicia.

## Código

- `src/main.c`: GATT, HID, conexiones, modo emparejamiento y reposo, y las dos identidades con sus anuncios.
- `src/targets.c`: tabla de destinos pura, con tests: huecos, lista de reconexión y codificación de `targets`.
- `src/keymap.c`: texto a teclas para ES, US y US Mac.
- `src/text_rx.c`: reensamblado de los trozos de TEXT.
- `src/crash_report.c`: registro de fallos en flash y watchdog.
