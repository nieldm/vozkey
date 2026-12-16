# firmware-pico

Firmware de la Raspberry Pi Pico W. Se presenta al equipo destino como teclado USB HID y escribe cada informe que la nice!nano le manda por UART. El protocolo está en [`docs/protocol.md`](../docs/protocol.md), sección "nice!nano ↔ Pico W (UART)".

## Qué hace

- Cada trama `HID_OUT` (0x10, 8 bytes) se envía tal cual al equipo destino como informe de teclado.
- Manda `STATE` (0x21) cuando cambia el montaje USB: bit 0 = USB destino montado. El bit 1 (teclado físico) queda a 0 hasta el PR11.
- Manda `PING` (0x22) cada segundo.
- Tres segundos sin `PING` de la nice!nano cuentan como enlace caído: suelta todas las teclas.
- Las tramas con CRC malo se descartan.
- `KBD_IN` (teclado físico) no está todavía (PR11).

## Compilar

Hace falta `arm-none-eabi-gcc`, `cmake` y el pico-sdk con submódulos (TinyUSB):

```sh
git clone -b 2.1.1 https://github.com/raspberrypi/pico-sdk.git ~/pico-sdk
git -C ~/pico-sdk submodule update --init lib/tinyusb
cd firmware-pico
cmake -S . -B build -DPICO_SDK_PATH=$HOME/pico-sdk
cmake --build build -j
```

Sale `build/vozkey_pico.uf2`. La placa por defecto es `pico_w`.

## Tests

El códec de tramas (`src/frame.c`) es C puro y se prueba en el ordenador:

```sh
firmware-pico/tests/run.sh
```

## Flashear

1. Desconecta la Pico W, mantén pulsado BOOTSEL y conéctala por USB. Aparece la unidad `RPI-RP2`.
2. Arrastra `build/vozkey_pico.uf2` a la unidad (o usa `scripts/flash-pico.sh`). La placa se reinicia sola.

## Cableado

| nice!nano | Pico W |
| --- | --- |
| P0.06 (TX) | GP1 (RX, pin 2) |
| P0.08 (RX) | GP0 (TX, pin 1) |
| GND | GND (pin 3) |

UART0 a 115200 8N1, niveles de 3,3 V en ambas placas. El USB de la Pico W va al equipo destino.
