# VozKey

Dicta en el iPhone y el texto llega como pulsaciones de teclado a cualquier equipo (Steam Deck, Mac, PC) sin instalar nada en él.

- `ios-app/`: app SwiftUI. Dictado local y envío por Bluetooth LE.
- `firmware-nrf/`: nice!nano v2 (nRF52840, Zephyr). Teclado Bluetooth para hasta 4 destinos, en modo single o broadcast.
- `firmware-pico/`: Raspberry Pi Pico W. Teclado USB y entrada de un teclado USB físico.
- `docs/protocol.md`: mensajes entre las tres piezas.

Licencia MIT.
