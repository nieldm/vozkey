# El Mando es un gamepad HID genérico por Bluetooth, no XInput

El Mando sale de la nice!nano como un gamepad HID genérico, con el VID/PID de VozKey, en el mismo servicio HID que el teclado. No es un mando XInput: XInput es un protocolo USB propio de Microsoft (clase vendor, driver `xusb22`) y no existe por Bluetooth. Hacerse pasar por un mando Xbox Bluetooth (VID/PID de Microsoft) haría que Windows cargara su driver, que espera el descriptor exacto del mando real.

Así el Mando llega a Windows, Linux y Steam Deck sin la Pico ni cable. En Windows lo ven DirectInput y Steam Input, que lo traduce a XInput para los juegos que solo aceptan XInput. Si un juego necesita XInput nativo, la Pico puede añadirlo por USB más adelante, como hace GP2040-CE.

## Consecuencias

- Al añadir el informe del gamepad cambia el descriptor HID. Los ordenadores guardan el descriptor en caché, así que cada destino tiene que olvidar VozKey y volver a emparejarla una vez.
- El descriptor ya trae los sticks y los gatillos, aunque la primera versión solo manda botones, para que la pantalla de mando con sticks no obligue a volver a emparejar.
- El framework GameController de macOS no reconoce gamepads genéricos, así que muchos juegos de Mac no verán el Mando.
