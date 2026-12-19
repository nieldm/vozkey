# Captura y entrega de imágenes en VozKey

**Revisado:** 19 de diciembre de 2026  
**Estado:** dirección aceptada para capturas ocasionales; implementación pendiente.

## Tema principal

VozKey puede aceptar imágenes desde fuentes distintas y decidir explícitamente qué hacer con ellas: mostrarlas o entregarlas a un agente. Las fuentes discutidas son la pantalla de un ordenador y la cámara del iPhone. El primer alcance es una captura puntual bajo demanda, no vídeo continuo.

## Decisiones aceptadas en la conversación

- El usuario o el agente puede solicitar una captura puntual.
- La cámara del iPhone debe quedar habilitada para esa sesión, con indicador visible; sin transmisión continua.
- La imagen puede mostrarse o enviarse a un agente, y enviar al agente requiere opción explícita.
- Las imágenes se mantienen temporalmente en memoria y se descartan al terminar; no se guarda un historial por defecto.
- Para el Mac, la captura se habilita cuando hay conexión USB del destino y el Mac comparte Wi-Fi/red local con el iPhone.
- Los píxeles viajan directamente por red del cliente al iPhone. La nice!nano sigue llevando el HID y las órdenes, sin actuar como proxy de imagen.

## Flujo y piezas

```text
Usuario o agente pide captura
            ↓
      Coordinador de captura
            ↓
  Fuente: cámara / pantalla Mac / pantalla Deck
            ↓
  Imagen + fuente + hora + dimensiones
            ↓
      Router de imágenes
        ↙           ↘
   Vista previa   Agente autorizado
```

Una interfaz común para una imagen capturada permite añadir fuentes sin atar la captura a un proveedor de IA. La información mínima útil es una imagen, su fuente, fecha/hora y dimensiones; un identificador de solicitud permitiría emparejar respuesta y petición.

## Mac

- Usar ScreenCaptureKit para capturar una pantalla, ventana o aplicación seleccionada.
- macOS requiere permiso de grabación de pantalla. Apple recomienda el selector del sistema para elegir el contenido a compartir.
- VozKey ya tiene un cliente USB en [USBClient.swift](../../desktop/mac/VozKeyMac/USBClient.swift) y puede enviar mensajes DATA; hoy los datos JSON de apps/ventanas usan fragmentos de 120 bytes, hasta 128 fragmentos por mensaje (15.360 bytes como máximo), ensamblados por [DataAssembler](../../ios-app/VozKey/Board/ClientData.swift).
- Ese camino podría servir para una miniatura pequeña, pero el formato actual interpreta DATA como JSON y el tramo placa→iPhone sigue siendo BLE. No es adecuado para imágenes frecuentes. Para una captura útil, el Mac debe enviar la imagen directamente al iPhone por Wi-Fi, sin pasar los píxeles por la placa.
- La restricción USB es una condición de habilitación del primer alcance, no el transporte de la imagen.

Fuentes: [ScreenCaptureKit](https://developer.apple.com/documentation/ScreenCaptureKit), [captura macOS](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos?language=objc), [protocolo VozKey](../protocol.md).

## Steam Deck

El cliente actual de Decky usa hidraw para leer botones y BlueZ para hablar con la placa ([backend](../../desktop/decky/main.py), [interfaz](../../desktop/decky/src/index.tsx)); no captura ni envía imágenes. La Deck no tiene el cliente USB CDC de Mac, así que para ella la condición equivalente propuesta es Decky conectado a VozKey por BLE, captura habilitada y teléfono/Deck accesibles por la misma red Wi-Fi. Esa condición concreta aún no se ha confirmado.

Opciones de captura puntual en SteamOS:

| Método | Uso recomendado | Riesgo o limitación |
|---|---|---|
| `gamescopectl screenshot` / control de Gamescope | Primera prueba en Gaming Mode | El comando y las propiedades disponibles varían con la build de Gamescope; conviene detectar capacidad y reportar fallo. |
| Gamescope PipeWire | Si se necesita obtener fotogramas de una salida o se añade vídeo más adelante | Más complejidad; no garantiza seleccionar una superficie concreta ni excluir todos los overlays. |
| `grim`, `spectacle` u otra herramienta de escritorio | Captura en Desktop Mode | No es una ruta común de Gaming Mode y Desktop Mode. |

Un plugin reciente, Decky-LLM, documenta una cadena de métodos: `gamescopectl screenshot`, propiedad X11 de Gamescope, `grim`, `spectacle` e `import`; advierte que las rutas de Gamescope dependen de la versión. Es una referencia útil, no garantía de compatibilidad para VozKey.

Fuentes: [Decky-LLM: capturas y fallback](https://github.com/tetractius/Decky-LLM), [Gamescope de Valve](https://github.com/ValveSoftware/gamescope), [discusión sobre captura por superficie y overlays](https://github.com/ValveSoftware/gamescope/issues/2482).

## Cámara del iPhone

- Capturar una foto bajo demanda dentro de la app; no mantener una sesión de vídeo permanente en la primera versión.
- Requerir el permiso de cámara y una indicación clara mientras la fuente esté armada.
- Entregar el mismo tipo de objeto de imagen al router, pero no asumir que un localizador de controles GUI sea apropiado para escenas de cámara.
- Mantenerlo en memoria y descartarlo después de la vista previa o del agente.

## Transporte, privacidad y compatibilidad

- **Imágenes ocasionales:** JPEG puntual por una conexión directa Wi-Fi es suficiente como primera opción.
- **Descubrimiento:** Bonjour/Network framework es una opción para descubrir clientes en la misma red; iOS requiere declarar servicios Bonjour y explicar el acceso a la red local.
- **Autorización:** usar una sesión emparejada y autenticar el canal de imágenes. No confiar solo en que los dispositivos estén en la misma LAN.
- **Datos privados:** hacer visible la captura, pedir permiso y permitir detenerla. Antes de entregar a un proveedor de visión externo, mostrar/establecer esa ruta explícitamente.
- Si se quiere vídeo o capturas de alta frecuencia, diseñar otro protocolo con control de flujo, fotogramas descartables y límites de memoria; no ampliar ciegamente la cola BLE actual.

Fuentes: [Bonjour y Network framework](https://developer.apple.com/documentation/technotes/tn3151-choosing-the-right-networking-api), [privacidad de red local](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

## Preguntas abiertas

- ¿Debe Decky habilitar captura solo cuando el iPhone y la Deck estén en la misma red local y la conexión BLE con la placa esté activa?
- ¿El primer consumidor será solo la vista previa, o también se implementará un agente concreto?
- ¿Qué estrategia de autenticación se usará entre cliente y iPhone para el canal Wi-Fi?
- ¿Qué captura de Gamescope funciona en la Steam Deck física y en la versión de SteamOS objetivo?

## Recomendaciones

1. Implementar el contrato común de solicitud/captura/router con imágenes transitorias.
2. Probar primero captura puntual de Mac con ScreenCaptureKit y envío Wi-Fi directo; después validar Gamescope en Deck.
3. Mantener captura, transporte Wi-Fi, vista previa y proveedor de visión como piezas desacopladas.
4. No usar la cola DATA/BLE actual para vídeo; como máximo, considerar miniaturas de diagnóstico.

