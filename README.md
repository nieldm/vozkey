# VozKey

Dicta en el iPhone y el texto llega como pulsaciones de teclado a otro equipo: Steam Deck, Mac o PC. En el equipo de destino no hay que instalar nada, porque lo ve como un teclado Bluetooth normal. Si instalas el cliente de escritorio (app de barra de menús en el Mac, plugin de Decky Loader en la Deck), ganas push to talk y la app en foco.

```
iPhone (dictado local) ──BLE──▶ nice!nano (Zephyr) ──BLE HID──▶ hasta 4 equipos
          ▲                            │  ◀──GATT host── cliente de escritorio (opcional)
          └──── status / focus ────────┘
                                       └──UART──▶ Pico W ──USB──▶ 1 equipo (en desarrollo)
```

El reconocimiento de voz se hace en el iPhone, sin conexión. La placa recibe el texto, lo convierte en teclas según la distribución de cada destino y lo teclea.

## Qué hace

**Dictado y envío**
- Dictado en español en el propio iPhone, con el modelo de Apple (SpeechAnalyzer) o con Parakeet v3 o Whisper large-v3 turbo. Los dos últimos se descargan desde Ajustes > Modelo de voz (unos 600 MB cada uno) y escriben cada frase al detectar una pausa, con una sensibilidad ajustable. La pantalla principal muestra cuánto tardó el texto final; se puede ocultar.
- Live Activity en la Dynamic Island. Muestra el destino activo y anima cada comando, y permite seguir dictando con el teléfono bloqueado.
- **Pegar texto**: una caja para enviar texto copiado tal cual.
- **Historial**: cada dictado se guarda antes de enviarse, con su estado (enviado, fallido, cancelado). Desde ahí se copia o se reenvía. Un error nunca pierde el texto.
- **Cerrar sin enviar** mientras se dicta. El texto queda en el historial.
- **Textos largos**: se trocean al tamaño real del enlace. Por encima de 1024 bytes, el búfer de la placa, salen en varios mensajes seguidos.

**Comandos de voz.** Se dicen al final de lo dictado, antes de una pausa. Se pueden encadenar, por ejemplo "haz estos cambios intro enviar".

| Comando | Qué hace |
| --- | --- |
| enviar | Envía lo oído y sigue escuchando |
| intro, escape | Envía lo oído y pulsa esa tecla |
| borrar, cancelar | Descarta lo oído y sigue escuchando |
| cambiar a *destino* | Cambia de destino por nombre, "hueco 2", "todos" o "usb" |
| parar, terminar, dejar de escuchar | Envía lo oído y termina |

**Procesar.** Si la frase empieza con "procesa", el modelo de Pulir el dictado la procesa y solo se envía la respuesta: "procesa suma dos más dos enviar" escribe `4`. Sale resaltada en morado. Si el modelo no responde en 10 s, se envía el texto sin "procesa".

Las frases de cada comando se cambian en Ajustes > Comandos de voz. Ahí también se pueden añadir variantes de varias palabras, como "olvida eso", o desactivar un comando dejándolo sin frases.

Los comandos salen resaltados en la transcripción.

**Atajos y texto**
- **Atajos propios**: una frase que pulsa una secuencia de hasta 8 pasos. Cada paso es una combinación de teclas (⌘Q, ⌘A → Supr), un texto fijo ("/w Ana ") o el texto dictado. Un atajo puede tener variantes por destino, por ejemplo ⌘Q en el Mac y Alt+F4 en la Deck.
- **Abreviaturas**: "mi email" se sustituye por la dirección en cualquier parte de la frase. Salen en amarillo en la transcripción.
- **Corregir una palabra**: después de enviar, tocas la palabra mal oída y escribes la buena ("Ride" → "raid"). Desde entonces se corrige siempre.
- **Pulido opcional** con el modelo local de Apple (Foundation Models). Quita repeticiones y muletillas, arregla la puntuación y usa tu vocabulario. Tarda unos 0,7 s. Tiene salvaguardas para que nunca cambie el sentido ni toque comandos ni abreviaturas.

**Destinos y placa**
- **4 destinos Bluetooth** (huecos), cada uno con nombre, emoji, distribución y modo chat. La distribución puede ser ES, US o US Mac. El modo chat pulsa Enter antes y después de cada mensaje, pensado para el chat de un juego. Se puede escribir en un destino o en todos a la vez.
- **Modo emparejamiento**: se abre durante 60 s al encender la placa o desde la app. Fuera de esa ventana nadie nuevo puede emparejarse.
- **Reposo** tras 10 minutos sin uso.
- **"Solo al despertar"**, opción por destino: la placa no se anuncia para ese equipo, así no lo despierta (por ejemplo la Deck). Al dictarle, lo despierta y espera a que conecte.
- **Dos identidades Bluetooth**: el iPhone se conecta por una identidad propia que no es un teclado, así iOS conserva su teclado en pantalla y ningún destino reacciona a ella.

**Desde el escritorio** (opcional)
- **Push to talk**: un botón en el equipo de destino empieza y para el dictado en el iPhone. En la Deck es R4 por defecto, configurable desde el menú ···. En el Mac es un atajo global, por defecto ⌃⌥Espacio, en modo mantener o pulsar. El iPhone tiene que tener VozKey delante: iOS no deja empezar a grabar en segundo plano.
- **App en foco**: cada cliente dice qué app tiene delante ("World of Warcraft: Forever") y el iPhone la muestra debajo del estado.
- **Modo chat según la app**: el destino pasa a modo chat cuando una app de la lista está en foco (por defecto, WoW) y lo quita con las demás. En modo chat el texto se parte en líneas de 255 caracteres, una por mensaje.
- **Atajos por app**: un atajo puede valer solo en una app. Si hay dos con la misma frase, gana el de la app en foco.

**Panel** (tipo Stream Deck)
- Páginas de botones que se cambian con swipe y se pueden ordenar. La primera es automática, "Apps abiertas", con las apps y ventanas del Mac.
- Cruceta y A/B alrededor del micrófono, asignables a cualquier botón del panel.
- Acciones en el equipo: el Mac abre apps, ejecuta Atajos, cambia volumen y salida de audio, manda teclas multimedia y abre enlaces. La Deck usa `pactl`, MPRIS, Steam y comandos. Las teclas multimedia y la lista de ventanas del Mac necesitan el permiso de Accesibilidad.
- Todo pasa por la placa (frame `DATA`), así que funciona sin Wi-Fi.

Los clientes usan la conexión Bluetooth que el equipo ya tiene con la placa y escriben en la característica `host`. No hace falta emparejar nada más.

## Hardware

- nice!nano v2 o un clon nRF52840 Pro Micro con bootloader UF2.
- iPhone con iOS 27. El pulido necesita Apple Intelligence.
- Opcional, en desarrollo: Raspberry Pi Pico W para el destino USB y para conectar un teclado físico.

## Puesta en marcha

1. **Firmware**: ver [`firmware-nrf/README.md`](firmware-nrf/README.md). Con el entorno de Zephyr listo, `scripts/flash-nrf.sh` compila y graba la placa.
2. **App**: ver [`ios-app/README.md`](ios-app/README.md).
3. **Cliente de escritorio** (opcional): ver [`desktop/README.md`](desktop/README.md).
4. **Emparejar**: enciende la placa. Durante los primeros 60 s, abre la app (el iPhone queda como control) y empareja cada equipo desde sus ajustes de Bluetooth, donde aparece como "VozKey". Más tarde, "Emparejar equipo nuevo" en Destinos vuelve a abrir la ventana.

## Estructura

- `ios-app/`: app SwiftUI, extensión de Live Activity y tests (`xcodegen`).
- `firmware-nrf/`: firmware Zephyr para la nice!nano, con tests en el host (`tests/run.sh`).
- `firmware-pico/`: firmware de la Pico W (en desarrollo).
- `desktop/mac/`: app de barra de menús para el Mac (`xcodegen`) y `ptt.swift`, una herramienta de línea de comandos (`on`/`off`).
- `desktop/decky/`: plugin de Decky Loader para la Steam Deck.
- `docs/protocol.md`: todos los mensajes entre iPhone, placa y Pico, los estados de la placa y las identidades.
- `scripts/flash-nrf.sh`: compila y graba la nice!nano.

## Estado

Funciona y está probado en uso real con un Mac y una Steam Deck, incluidos push to talk con R4, la app en foco desde la Deck y la lista de apps del Mac en el Panel.

**Falta, con hardware**
- Prueba de WoW en la Deck y medida de latencia ([#31](https://github.com/nieldm/vozkey/issues/31)).
- Batería ([#32](https://github.com/nieldm/vozkey/issues/32)).
- Destino USB y teclado físico con la Pico ([#33](https://github.com/nieldm/vozkey/issues/33), borrador en #8).
- Caja ([#34](https://github.com/nieldm/vozkey/issues/34)).

**Por confirmar en vivo**
- Cada acción del Panel en el Mac y en la Deck, y que la tarjeta principal coincida con "Apps abiertas" ([#35](https://github.com/nieldm/vozkey/issues/35)).

**Siguiente**
- Información de los juegos de la Deck por el canal `DATA` ([#36](https://github.com/nieldm/vozkey/issues/36)).
- Tema Retro en la hoja "Organizar páginas" ([#37](https://github.com/nieldm/vozkey/issues/37)).
- Teclas multimedia como informe HID en el firmware ([#38](https://github.com/nieldm/vozkey/issues/38)).

Licencia MIT.
