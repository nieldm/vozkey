# Push-to-talk (prototipo)

Objetivo: un botón en un equipo destino (Steam Deck, Mac) empieza y para el dictado en el iPhone.

## ¿Puede iOS empezar a grabar en segundo plano?

Lo que dicen las fuentes (inferido, sin medir todavía):

- Con `UIBackgroundModes` `audio` una grabación que ya está en marcha sigue en segundo plano. Empezar una nueva desde segundo plano falla con `AVAudioSessionErrorCodeCannotStartRecording` (`!rec`, 561145187) o `561015905` (`!pla`) al activar la sesión. [Foro 120038](https://developer.apple.com/forums/thread/120038), [Foro 751866](https://developer.apple.com/forums/thread/751866), [Foro 771457](https://developer.apple.com/forums/thread/771457).
- `bluetooth-central` despierta la app con la notificación unos segundos, pero no da permiso para el micrófono.
- `AudioRecordingIntent` (App Intents) es la vía oficial para grabar desde un control o un atajo, y exige una Live Activity. Según DTS la sesión tiene que empezar en primer plano; los intents de la Live Activity solo gestionan una sesión ya abierta. Con la pantalla bloqueada hay informes de fallo `561015905`. [Foro 815725](https://developer.apple.com/forums/thread/815725), [Foro 836958](https://developer.apple.com/forums/thread/836958).
- La Live Activity por sí sola no da tiempo de ejecución ni permiso de micrófono.

Truco legítimo que queda: mantener la sesión de audio activa mientras el push-to-talk está armado (indicador naranja siempre encendido, más batería). Si la sesión no se cierra, la app no queda suspendida y arrancar el reconocedor no es "empezar a grabar". Esto es lo que mide el interruptor "Mantener micrófono activo".

## Prototipo en la app

Botón de la mano en la barra superior. Modos:

- **Cambio de conexión**: sin tocar el firmware. Cada cambio de la máscara de conectados en `status` alterna el dictado. Se prueba apagando y encendiendo el Bluetooth de un destino.
- **Bit PTT**: la propuesta de abajo; necesita firmware nuevo.

El registro apunta cada disparo con el estado de la app (`fg`, `bg`, `locked`) y si el dictado llegó a `listening` o el error.

## Propuesta de protocolo

Los destinos solo hablan HID con la placa; no tienen acceso a `command`. El informe de salida del teclado (LEDs) ya existe en el mapa HID, así que el cliente de escritorio lo usa:

- El cliente pone a 1 el bit 4 (Kana) del informe de LEDs mientras el botón está pulsado y lo pone a 0 al soltar. En Linux se escribe el LED `kana` del dispositivo de entrada; en macOS con IOHIDDevice.
- La placa copia ese bit, de cualquier destino conectado, a `status` byte 4 bit 4 (PTT) y notifica.
- El iPhone empieza a dictar con el flanco de subida y para con el de bajada.

Sin cambiar la versión del protocolo: es un bit nuevo en un byte de flags que hoy está a 0.
