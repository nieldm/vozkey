# Circuito en protoboard

La nice!nano v2 con batería, carga rápida por su propio USB-C, dos Botones físicos, un botón de reset y una OLED SH1106 de 1,3" por I2C.

## Piezas

- nice!nano v2
- LiPo 103450, 1 celda, 2000 mAh
- Cargador HW-107 (TP4056 con protección DW01, 6 pads), a 1 A de fábrica: unas 3 h de carga
- OLED SH1106 1,3" I2C de 4 pines, dirección 0x3C
- 3 pulsadores (dos Botones y reset)
- Interruptor deslizante SPDT
- Condensadores de 10 µF y 100 nF

## Conexiones

![Diagrama de cables](protoboard.svg)

El diagrama sale de `protoboard.yml`; regenéralo con `scripts/circuit.sh` al cambiar una conexión.

| Desde | Hasta |
|---|---|
| VBUS del USB-C de la nice!nano, antes del diodo / GND | HW-107 IN+ / IN- |
| Celda + / − | HW-107 B+ / B- |
| HW-107 OUT+ | interruptor → nice!nano B+ |
| HW-107 OUT- | nice!nano B- (GND común) |
| OLED VCC / GND | nice!nano VCC / GND, con 10 µF y 100 nF entre ambos junto a la OLED |
| OLED SDA / SCL | P0.17 (D2) / P0.20 (D3) |
| Botón de push to talk | P0.09 ↔ GND |
| Botón de siguiente destino | P0.10 ↔ GND |
| Botón de reset | RST ↔ GND |

## Notas

- Un solo USB-C, el de la nice!nano, lleva datos (log, flasheo, Destino USB) y alimenta el HW-107. El micro-USB del HW-107 queda sin usar. La carga de la placa (~100 mA) y la del HW-107 van en paralelo.
- El punto de VBUS se busca con el multímetro: 5 V con el cable puesto y 0 V sin él. Después del diodo, la batería podría volver hacia el pin.
- El pin VCC de la nice!nano lo corta P0.13: el firmware tiene que ponerlo a 1 para encender la OLED, y puede apagarla del todo.
- P0.09 y P0.10 son los pines NFC: necesitan `CONFIG_NFCT_PINS_AS_GPIOS=y`. Los botones usan el pull-up interno y el antirrebote va por firmware, sin componentes.
- El nivel de batería se lee por la medición interna de VDDH, sin divisor externo.
- El botón de reset va directo entre RST y GND, sin resistencia ni condensador: RST ya tiene pull-up interno. Un toque reinicia el firmware; dos toques seguidos entran al bootloader (aparece `/Volumes/NICENANO`), lo que hace falta para flashear cuando el toque a 1200 baudios no responde.

## Antena y alcance

- La nice!nano v2 lleva la antena integrada en la placa, sin conector u.FL/IPEX. No se le pone antena externa: habría que cortar la pista y soldar un pigtail en la salida de RF, ya ajustada a la antena original, y sin el ajuste correcto el alcance empeora.
- Al montar el circuito, el extremo de la antena (el lado opuesto al USB-C) queda libre: sin la LiPo, cables ni metal encima o debajo, y lejos de la OLED.
- La caja no puede ser de metal.
- Si falta alcance, primero subir la potencia de transmisión a +8 dBm con `CONFIG_BT_CTLR_TX_PWR_PLUS_8=y` en `firmware-nrf/prj.conf` (gasta algo más de batería).
- Si hace falta antena externa de verdad, cambiar a un módulo nRF52840 con conector IPEX (por ejemplo, algunos Ebyte E73); el firmware sirve casi igual, con otro overlay de pines.
