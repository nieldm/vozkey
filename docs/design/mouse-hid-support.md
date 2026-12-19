# Soporte de ratón HID en VozKey

**Revisado:** 19 de diciembre de 2026  
**Estado:** propuesta; aún no implementada ni validada en hardware.

## Tema principal

VozKey puede añadir un ratón HID junto al teclado y al Mando. El MVP propuesto es un trackpad relativo en el iPhone que emite movimiento, botones y rueda a un único destino seleccionado. No requiere captura de pantalla, aunque las capturas podrían ayudar a comprobar dónde quedó el puntero.

## Evidencias actuales

- [Firmware principal](../../firmware-nrf/src/main.c): el mapa HID Bluetooth incluye teclado y Mando; USB los separa en interfaces independientes por compatibilidad con macOS.
- [Firmware USB](../../firmware-nrf/src/usb.c): registra y envía informes de teclado y Mando por interfaces HID separadas.
- [Protocolo](../protocol.md): `MANDO` es el comando `0x0F`, recibe el estado completo del mando y se dirige a un hueco Bluetooth o a USB; no admite broadcast.
- [UI del Mando](../../ios-app/VozKey/Pad/MandoView.swift) y [runner](../../ios-app/VozKey/Pad/MandoRunner.swift): muestran el patrón de entrada sostenida, selección de destino, estado más reciente y liberación de seguridad.
- [Pad](../../ios-app/VozKey/Pad/Pad.swift): las acciones configurables actuales son teclas, acciones del cliente y botones del Mando.

## Diseño mínimo recomendado

### Informe HID

Añadir un informe de ratón estándar con:

- botones en estado actual;
- movimiento relativo X/Y;
- rueda vertical y, si hace falta, horizontal.

Publicarlo en el mapa HID Bluetooth y como interfaz USB diferenciada. Evitar cambiar el informe del teclado o del Mando. En el protocolo actual, `0x10` queda después de `MANDO`; confirmar que siga libre al implementar.

### Transporte y estado

- Enviar estado reciente, no una cola larga de movimientos atrasados.
- Dirigirlo a un único slot Bluetooth o al destino USB; no usar broadcast en el MVP.
- Enviar estado neutral al terminar el gesto, desconectar, cambiar de destino o recibir timeout.
- Limitar la frecuencia de informes según lo que aguanten BLE, USB y el host.
- Mantener la conversión de texto y los atajos sin cambios.

### Interacción propuesta en iPhone

La propuesta conversada fue:

- arrastrar un dedo para mover el cursor;
- tocar para clic izquierdo;
- mantener pulsado y mover para arrastrar;
- gesto de dos dedos para scroll.

La superficie puede vivir en el pad. Ratón absoluto, aceleración configurable, clic derecho y múltiples botones quedarían fuera del MVP salvo necesidad demostrada.

## Diferencia con ESP32 iPhone Agent

Ese proyecto necesita orientar el puntero hacia píxeles de una pantalla de teléfono. Por eso tiene calibración, movimientos de origen conocido, pacing y coordenadas absolutas en algunas builds. VozKey aún no recibe la imagen ni conoce la posición del cursor del ordenador; copiar su calibración a ciegas no aportaría exactitud. Para VozKey, el punto inicial es un trackpad relativo; coordenadas absolutas requerirían además posición conocida del cursor o entrada específica del sistema operativo.

Fuente externa: [firmware HID del ESP32 iPhone Agent](https://github.com/onehumanbeing/esp32-iphone-agent/blob/main/hardware/hid_bridge/hid_bridge.ino) y [protocolo BLE](https://github.com/onehumanbeing/esp32-iphone-agent/blob/main/docs/ble-protocol.md).

## Preguntas abiertas

1. **Gestos:** ¿arrastrar mueve, tocar hace clic, mantener y arrastrar selecciona, y dos dedos hace scroll?
2. **Destino:** ¿el ratón controla solo un destino seleccionado, igual que el Mando, sin broadcast?
3. ¿Se necesita clic derecho en el primer incremento o basta con un botón separado en el pad?
4. ¿Qué hosts se van a probar primero: Mac y Steam Deck, y también Windows/Linux genérico?

Las dos primeras preguntas se plantearon explícitamente y están pendientes de respuesta. Las demás son decisiones que conviene cerrar al implementar.

## Recomendaciones y verificación

1. Implementar primero movimiento relativo, clic izquierdo, arrastre y scroll para USB y Bluetooth.
2. Mantener un estado neutral y timeout de liberación como salvaguarda.
3. Escribir pruebas de codificación/parsing del nuevo comando y de estado/timeout en firmware; tests del protocolo y runner de app.
4. Probar puntero y rueda en Mac y Steam Deck reales. La compatibilidad del descriptor y la sensibilidad no se pueden dar por verificadas solo con tests de host.

