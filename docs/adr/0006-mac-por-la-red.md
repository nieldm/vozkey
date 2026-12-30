# El Mac por la red: Bonjour y TLS con clave precompartida

**Estado:** aceptada el 30 de diciembre de 2026.

## Contexto

Sin placa, el iPhone no puede teclear en un Ordenador ([#73](https://github.com/nieldm/vozkey/issues/73), fase 3). La app del Mac ya ejecuta las acciones de HOST_ACTION y manda sus Apps abiertas; le faltaba recibir texto y teclearlo. Un servicio que teclea en el Mac es, sin autenticar, ejecución de código para cualquiera de la misma wifi: «abre Terminal», `rm -rf ~`, Enter.

## Decisión

- **Transporte:** Bonjour en la red local (`_vozkey._tcp`), con Network.framework: `NWListener` en el Mac, `NWBrowser` en el iPhone. Tailscale o un host escrito a mano quedan para más adelante.
- **Mismo protocolo que la placa.** Las tramas TCP llevan los bytes de `command`, `status`, `targets`, `focus` y `data` ([protocolo](../protocol.md#mac-por-la-red)). El Mac es la placa y su único destino, `0xFD`. En el iPhone es un transporte más de `VozKeyLink`, como la Placa simulada, así que las features no cambian.
- **Prioridad:** el Mac por la red se usa solo mientras no hay placa lista ni Placa simulada.
- **Confianza:** toda conexión es TLS 1.2 con clave precompartida. El Mac solo escucha con un iPhone emparejado o con un código a la vista. Una conexión cuyo saludo TLS falla nunca llega a leer tramas, y la de emparejamiento solo intercambia claves: lo único que llega a teclear es el enlace con la clave guardada.
- **Emparejar:** el Mac muestra un código de 6 cifras durante 120 s y el iPhone lo escribe. El código es la clave del TLS de emparejamiento. Dentro, los dos intercambian claves X25519 efímeras y guardan en el Llavero de cada uno la clave del enlace, derivada con HKDF del secreto compartido y del código. Tres códigos mal escritos cierran el emparejamiento.
- **Un iPhone por Mac.** Emparejar otro sustituye al anterior. El Mac tiene un interruptor que lo apaga todo y «Olvidar iPhone»; el iPhone, «Olvidar este Mac».
- **Teclear:** `CGEventKeyboardSetUnicodeString`, sin tablas de distribución; KEY_COMBO y MEDIA con los códigos de tecla del Mac. Necesita el permiso de Accesibilidad, que la app del Mac pide y muestra.

## Alternativas descartadas

- **El código como clave del enlace.** Es lo que hace el ejemplo TicTacToe de Apple. Con 6 cifras, quien grabe un saludo TLS prueba el millón de códigos sin conexión. Con X25519 dentro, el código solo sirve en el momento de emparejar.
- **Certificados autofirmados con huella confirmada.** Más código en los dos lados (generar, guardar y comparar certificados) para lo mismo que da la clave precompartida.
- **Un PAKE (SRP, SPAKE2).** Protegería también contra quien adivina el código en vivo, pero no hay uno en CryptoKit. Un atacante activo tiene un intento por emparejamiento, y tres fallos lo cierran.

## Consecuencias

- `NetworkFrame.swift` y `NetworkChannel.swift` viven en `ios-app/VozKey/Board/` y el proyecto del Mac los compila también: un formato, una fuente.
- La Placa simulada y el Mac por la red no se mezclan: con la simulada encendida, el Mac no se usa.
- El iPhone solo busca por Bonjour con un Mac emparejado o con la pantalla «Mac por la red» abierta, así quien usa la placa nunca ve el aviso de la red local.
- Si el Mac no tiene Accesibilidad, el texto llega pero no se teclea; el Mac lo dice en su menú, el iPhone no se entera.
