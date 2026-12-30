# Protocolo VozKey

Toda la lógica de destinos, distribuciones y atajos vive en la nice!nano. El iPhone envía texto y órdenes. Los enteros de varios bytes van en little-endian.

## Destinos

| Id | Destino |
| --- | --- |
| 0x00–0x07 | Hueco Bluetooth 0–7 |
| 0xFD | Mac por la red: la app del Mac sin placa (ver [Mac por la red](#mac-por-la-red)). Ninguna placa lo usa |
| 0xFE | USB: el puerto USB de la propia nice!nano |
| 0xFF | Broadcast (todos los conectados) |

Distribución: `0` = US, `1` = ES (por defecto), `2` = US Mac (teclado US en macOS: ¿ ¡ ñ y tildes con las combinaciones de Option). Modo chat: `0` = no, `1` = Enter antes y después de cada mensaje.

## iPhone ↔ nice!nano (Bluetooth LE)

Servicio `VozKey`: `59955853-3d47-4faa-be9a-2a65ec739a65`

| Característica | UUID | Propiedades |
| --- | --- | --- |
| `command` | `a2ec7296-fa78-4d1e-b0b2-e9dc195b54c2` | Write (con respuesta) y Write sin respuesta (solo MANDO), cifrado |
| `status` | `445de425-e025-4476-811a-4d4d3c65c04c` | Read, Notify, cifrado |
| `targets` | `7c12b60e-01bf-45d0-965f-1eabf6947bc7` | Read, Notify, cifrado |
| `host` | `3f6b2c1e-8d4a-4b7e-9c21-5e0d7a4f91b3` | Write (con respuesta), cifrado. Solo destinos |
| `focus` | `9a1d47c2-6e3b-4f08-a5d6-2b8c0e71f4a9` | Notify, al iPhone |
| `action` | `c4e8a0b2-5d31-4a7f-8e19-6b2f0d93a7c5` | Notify, a los clientes de escritorio |
| `data` | `5b7d2e91-0c46-4f3a-9d82-71e4a6c3b0f8` | Notify, al iPhone |

**`host`.** Lo escribe el cliente de escritorio (app del Mac, plugin de la Deck) sobre su propia conexión de teclado. La placa sabe el hueco por la conexión; una conexión que no es un destino recibe "write not permitted".

| Tipo | Nombre | Contenido |
| --- | --- | --- |
| 0x01 | PTT | 1 byte: 1 pulsado, 0 suelto. Se refleja en `status` byte 4 bit 4 |
| 0x02 | FOCUS | nombre de la app en foco, UTF-8, hasta 32 bytes. Vacío = sin dato |
| 0x03 | DATA | `seq` (1) y hasta 120 bytes de un mensaje para el iPhone. Bits 0–6 de `seq`: número de trozo (0–127); bit 7: último trozo |

**`focus`.** `[hueco, nombre UTF-8]`, una notificación por destino cuando cambia. Al desconectarse un destino llega su hueco con nombre vacío.

**`data`.** `[hueco, seq, trozo]`. La placa reenvía cada trozo DATA al iPhone en cuanto llega, sin juntarlos ni leerlos. El iPhone junta los trozos de cada hueco: el trozo 0 empieza un mensaje y un salto en la numeración lo descarta. Si la cola de la placa está llena, la escritura falla y el cliente reintenta. El mensaje es JSON: `{"apps":[{"id":"com.apple.Safari","name":"Safari","active":true,"windows":["Inicio"]}]}`. `windows` sigue el menú Ventana de la app, que lista las ventanas de todos los Spaces; sin él, las del Space actual. El cliente lo manda solo cuando recibe la acción 14 (el iPhone la pide al abrir Apps abiertas o con su botón Actualizar); la app en foco va aparte, por `focus`.

**`action`.** `[acción, argumento UTF-8]`, reenviado desde HOST_ACTION a cada cliente de los destinos pedidos que esté suscrito. Las acciones están en la tabla de HOST_ACTION.

La conexión que escribe en `command` queda marcada como control. La placa nunca le envía informes HID.

### Identidades

La placa tiene dos identidades Bluetooth, cada una con su propia dirección y su propio anuncio.

| Identidad | Para | Anuncio | Servicio HID |
| --- | --- | --- | --- |
| 1, control | El iPhone | Siempre, con el UUID del servicio `VozKey`, sin nombre y no descubrible (sin la flag General), así los ordenadores no lo listan | Lectura y escritura denegadas, así iOS no la trata como teclado |
| 0, teclado | Los destinos | General con nombre "VozKey" solo en emparejamiento. Fuera de él, sin nombre y abierto solo a un destino desconectado, por la lista de admitidos | Normal |

Ningún destino conoce la dirección de control, así que su anuncio no despierta a un equipo dormido. Solo el iPhone puede ser control, y solo desde la identidad 1. Si varios destinos esperan reconexión, el anuncio les va tocando por turnos de 5 s. No es un anuncio dirigido: los equipos con dirección privada, como Android y las Quest, no respondían a él.

### `command`

El primer byte es el tipo.

| Tipo | Mensaje | Bytes después del tipo |
| --- | --- | --- |
| 0x01 | TEXT | `seq` (1), texto UTF-8 |
| 0x02 | SET_TARGET | destino (1) |
| 0x03 | SET_LAYOUT | hueco 0–7 o `0xFE` (1), distribución (1) |
| 0x04 | SET_CHAT_MODE | hueco 0–7 o `0xFE` (1), 0/1 (1) |
| 0x05 | PAIR_NEW | hueco 0–7 (1). Abre emparejamiento 60 s |
| 0x06 | FORGET | hueco 0–7 (1) |
| 0x07 | KEY | tecla (1): `0x01` Enter, `0x02` Retroceso, `0x03` Escape |
| 0x08 | SET_NAME | hueco 0–7 o `0xFE` (1), nombre UTF-8 (0–17 bytes; vacío borra) |
| 0x09 | SET_ICON | hueco 0–7 o `0xFE` (1), icono UTF-8, normalmente un emoji (0–8 bytes; vacío borra) |
| 0x0A | SET_WAKE_ONLY | hueco 0–7 (1), 0/1 (1). `1`: el destino solo conecta cuando VozKey lo despierta |
| 0x0B | WAKE | hueco 0–7 (1). Deja conectar a ese destino durante 15 s |
| 0x0C | OPEN_PAIRING | Sin datos. Abre emparejamiento 60 s; un equipo nuevo ocupa el primer hueco libre |
| 0x0D | KEY_COMBO | destino (1): hueco 0–7, `0xFE` o `0xFF` (los seleccionados), y de 1 a 8 pasos de modificadores (1) + tecla HID (1, no `0`) |
| 0x0E | HOST_ACTION | destino (1): hueco 0–7, `0xFE` o `0xFF` (los seleccionados), acción (1, no `0`) y argumento UTF-8 (0–64 bytes). La placa lo reenvía por `action`, o por el canal del cliente por USB |
| 0x0F | MANDO | hueco 0–7 o `0xFE` (1) y el informe del Mando (9) |
| 0x10 | MEDIA | destino (1): hueco 0–7, `0xFE` o `0xFF` (los seleccionados), y el uso Consumer (2, little-endian, de `0x0001` a `0x03FF`) |
| 0x11 | SET_MANDO | hueco 0–7 (1), 0/1 (1). `0`: ese equipo ve solo el teclado |

**KEY_COMBO.** Pulsa y suelta cada paso en orden, por ejemplo ⌘A y luego Supr. Un paso sin modificadores es una tecla sola. Los modificadores son la máscara del informe HID: bit 0 Ctrl izq., 1 Shift izq., 2 Alt izq., 3 GUI izq. (Cmd o Super), 4–7 los mismos a la derecha. La tecla es un código de uso HID (`0x14` = Q). Con un hueco concreto solo llega a ese hueco si está conectado, sin despertarlo ni mirar el destino activo; así el iPhone manda a cada destino su variante del atajo. Con `0xFF` sigue el destino activo como TEXT.

**MEDIA.** La placa pulsa y suelta una tecla multimedia como informe HID 3 (Consumer Control): funciona en cualquier destino, sin cliente de escritorio. Los usos que manda VozKey: `0x00B8` Expulsar (en iPhone y iPad muestra u oculta el teclado en pantalla mientras la placa es su teclado), `0x00CD` play/pausa, `0x00B5` siguiente, `0x00B6` anterior, `0x00E2` silenciar, `0x00E9` y `0x00EA` subir y bajar volumen. El destino se elige como en KEY_COMBO. Por USB el informe va en la interfaz del teclado, detrás de su colección. Un equipo emparejado antes de este informe recibe *Service Changed* y vuelve a leer el mapa; si no lo ve, hay que olvidarlo y emparejarlo de nuevo.

**HOST_ACTION.** Botones del panel que ejecuta el cliente de escritorio, no la placa. Sin cliente suscrito la acción se pierde y la placa lo registra en el log.

| Acción | Nombre | Argumento | Mac | Deck |
| --- | --- | --- | --- | --- |
| 1 | Abrir app | nombre o id de Steam | `open -a` | `steam://rungameid/<id>` o comando |
| 2 | Ejecutar | atajo o comando | `shortcuts run` | `sh -c` |
| 3, 4 | Subir, bajar volumen | — | AppleScript ±6 | `pactl` ±6 % |
| 5 | Silenciar | — | AppleScript | `pactl` |
| 6 | Fijar volumen | 0–100 | AppleScript | `pactl` |
| 7 | Salida de audio | parte del nombre | CoreAudio | `pactl set-default-sink` |
| 8, 9, 10 | Play/pausa, siguiente, anterior | — | teclas multimedia (Accesibilidad) | MPRIS |
| 11 | Abrir enlace | URL | NSWorkspace | `steam` o `xdg-open` |
| 12 | Cambiar a app | identificador o nombre de la app | activar o abrir; por nombre, solo una app abierta | — |
| 13 | Cambiar a ventana | `id⇥índice⇥título`; índice `-1` en un botón guardado | Accesibilidad: el elemento del menú Ventana (o la ventana) con ese título, si no el del índice. Si no está, activa o abre la app y avisa | — |
| 14 | Actualizar | — | manda `data` con las apps abiertas | — |

**MANDO.** El estado completo del Mando para un hueco concreto; no admite `0xFF`. El informe: botones (2, bit 0 = botón 1), cruceta (1: los 4 bits bajos, `0` arriba y de 45° en 45° en sentido horario hasta `7`, `8` suelta; los 4 altos a `0`), stick izquierdo X e Y (ejes X, Y), gatillo izquierdo y derecho (Z, Rz; `0` suelto), stick derecho X e Y (Rx, Ry); los sticks con `0x80` en el centro e Y creciendo hacia abajo. Los botones: 1 A, 2 B, 3 X, 4 Y, 5 LB, 6 RB, 7 LT, 8 RT, 9 Back, 10 Start, 11 clic stick izq., 12 clic stick der., 13 Guide. La placa lo reenvía al destino como informe HID 2. El iPhone lo manda sin respuesta y solo el último estado, para no hacer cola. Mientras haya algo pulsado repite el estado cada 200 ms; si pasan 500 ms sin MANDO, o se desconecta el iPhone, la placa suelta todo. Al mandar a otro hueco, el anterior se suelta. Ver [ADR 0001](adr/0001-mando-hid-generico-por-ble.md).

**SET_MANDO.** Con el Mando apagado, el equipo de ese hueco lee un mapa de informes sin el gamepad (solo teclado y teclas multimedia) y la placa no le manda MANDO. Los demás huecos siguen leyendo el mapa completo. Al cambiarlo, la placa manda *Service Changed* del servicio HID solo a ese equipo, que vuelve a leer el mapa y monta otra vez el teclado; si está desconectado, lo recibe al volver. Un equipo que no está suscrito a *Service Changed* se queda con el mapa que tenía hasta que se empareja de nuevo. El ajuste es del hueco: sobrevive a FORGET y PAIR_NEW, como la distribución y el modo chat. Por USB el Mando tiene su propia interfaz y no cambia.

**TEXT.** El byte `seq` lleva el número de trozo en los bits 0–6 (0–127, vuelve a 0) y el bit 7 marca el último trozo. Cada trozo carga como mucho `MTU − 5` bytes de texto (3 de cabecera ATT, 1 de tipo, 1 de `seq`). El emisor nunca parte un carácter UTF-8 entre trozos. El primer trozo de un mensaje tiene `seq` 0. Un trozo con `seq` 0 descarta cualquier mensaje a medias. Un trozo fuera de orden descarta el mensaje y la placa lo cuenta en `status`. El modo chat se aplica una vez por mensaje completo.

Una escritura mal formada responde con el error ATT `0x80` (tipo desconocido) o `0x81` (longitud o valor no válido).

### `status` (8 bytes)

| Byte | Campo |
| --- | --- |
| 0 | Versión del protocolo (`3`) |
| 1 | Destino activo (ver Destinos) |
| 2 | Máscara de conectados: bits 0–7 huecos BT (el USB va en el byte 4, bit 5) |
| 3 | Batería % (0–100, `0xFF` desconocida) |
| 4 | Flags: bit 0 escribiendo, bit 1 emparejamiento abierto, bit 2 teclado físico conectado, bit 3 reposo, bit 4 push to talk: algún destino tiene el LED Kana encendido (ver [push-to-talk](push-to-talk.md)), bit 5 USB conectado |
| 5 | Caracteres descartados en el último mensaje (satura en 255) |
| 6 | Trozos descartados por orden desde el arranque (satura en 255) |
| 7 | Segundos de emparejamiento restantes (0 cerrado, satura en 255) |

### `targets`

Un registro por hueco 0–7 y después USB (252 bytes en total). Una lectura los devuelve todos. Una notificación lleva tantos registros enteros como quepan en el MTU, así que la lista llega en varias; el iPhone sustituye cada registro por su id. Cada registro mide 28 bytes:

| Bytes | Campo |
| --- | --- |
| 0 | Id de destino |
| 1 | Flags: bit 0 emparejado, bit 1 conectado, bit 2 modo chat, bit 3 solo al despertar, bit 4 sin Mando |
| 2 | Distribución |
| 3–10 | Icono UTF-8, relleno con `0` (8 bytes) |
| 11–27 | Nombre UTF-8, relleno con `0` (17 bytes) |

El nombre y el icono los pone el iPhone con SET_NAME y SET_ICON. La placa los guarda y los olvida con FORGET o PAIR_NEW. En la versión 1 cada registro medía 20 bytes y no tenía icono. Hasta la versión 2 había 4 huecos, el byte 2 de `status` llevaba el USB en el bit 4 y la lista cabía en una notificación.

## Estados de la placa

| Estado | Cuándo | Quién puede conectar | Anuncio |
| --- | --- | --- | --- |
| Emparejamiento | 60 s tras encender, con PAIR_NEW u OPEN_PAIRING, y siempre que no haya iPhone de control | Cualquiera; se aceptan vínculos nuevos | Rápido |
| Activo | Hubo una escritura en `command` en los últimos 10 min | iPhone, destinos sin "solo al despertar" y destinos que se están despertando | Control rápido; teclado dirigido |
| Reposo | 10 min sin escrituras en `command` | iPhone y destinos que se están despertando | Control lento (1 s); teclado solo al despertar |

Fuera del emparejamiento la placa rechaza vínculos nuevos y solo acepta conexiones de su lista de permitidos. Las conexiones abiertas se mantienen al entrar en reposo. Cualquier escritura en `command` vuelve a Activo.

**Huecos dormidos.** Caben 8 equipos emparejados, pero como mucho 4 huecos Bluetooth están conectados a la vez, además del iPhone y el USB. Los demás duermen: no reciben el anuncio dirigido hasta que se despiertan. Elegir con SET_TARGET un hueco emparejado y desconectado lo despierta (como WAKE). Cuando un equipo conecta y ya había 4, la placa desconecta el hueco que lleva más tiempo sin usarse, nunca el destino activo ni el que acaba de conectar. Un hueco se usa al elegirlo, al despertarlo y al conectar.

**Despertar al dictar.** Si el destino activo es un hueco concreto y está desconectado, la placa lo despierta (como WAKE) y espera hasta 15 s a que conecte antes de escribir. En broadcast solo escribe en los conectados y no despierta a nadie.

## Destino USB

La nice!nano es también un dispositivo USB compuesto en su propio puerto: el puerto serie del log (y el reinicio al bootloader a 1200 baudios) y dos interfaces HID con los mismos informes que por Bluetooth: el teclado con las teclas multimedia (informes 1 y 3) y el Mando (informe 2). Van separadas porque macOS clasifica cada interfaz por su primera colección y no vería el Mando detrás del teclado. VID/PID `1209:0001` (pid.codes, de pruebas). El destino `0xFE` cuenta como conectado mientras el ordenador tenga el HID configurado; no se empareja. Si el ordenador duerme, la placa lo despierta con *remote wakeup* antes de escribir. Su distribución, modo chat, nombre e icono se guardan como los de un hueco (SET_LAYOUT, SET_CHAT_MODE, SET_NAME y SET_ICON aceptan `0xFE`). El LED Kana del teclado USB es push to talk como en Bluetooth.

### Canal del cliente por USB

Un segundo puerto serie CDC, con la interfaz llamada "VozKey cliente", lleva al cliente de escritorio del ordenador enchufado lo mismo que `host` y `action` por Bluetooth. El primer puerto sigue siendo el log. Cada mensaje va en una trama: `0x56`, longitud (1–128) y el mensaje. Una longitud fuera de rango hace que el lector busque el siguiente `0x56`.

- Del cliente a la placa: los mensajes de `host` (PTT, FOCUS, DATA) del destino `0xFE`. En `focus` y `data` el hueco es `0xFE`. Si la cola hacia el iPhone está llena, la placa espera en lugar de fallar, y el USB frena al cliente.
- De la placa al cliente: los mensajes de `action`, `[acción, argumento]`, cuando HOST_ACTION pide `0xFE`, o `0xFF` con el USB seleccionado.

El cliente cuenta como abierto mientras tenga DTR activo. Al cerrarlo, la placa suelta su push to talk y borra su app en foco. Un ordenador enchufado por los dos lados recibe cada acción dos veces, una por canal: la app del Mac la ejecuta una vez.

La Pico W, que iba a ser el destino USB y la entrada de un teclado físico, está descartada.

## Mac por la red

Sin placa, la app del Mac hace de placa y de su único destino, `0xFD`, por la red local. Habla los mismos bytes: el iPhone le manda las escrituras de `command` y ella contesta con los valores de `status`, `targets`, `focus` y `data`. Por qué y cómo se confía en ella: [ADR 0006](adr/0006-mac-por-la-red.md).

**Descubrimiento.** El Mac anuncia `_vozkey._tcp` por Bonjour con un registro TXT: `id`, un identificador fijo del Mac, y `pair=1` mientras muestra un código. Sin iPhone emparejado y sin código a la vista no escucha. El iPhone solo busca si tiene un Mac emparejado o tiene abierta la pantalla «Mac por la red».

**Tramas.** Cada mensaje por TCP es: tipo (1), longitud (4, little-endian) y la carga. Una longitud de más de 1 MiB cierra la conexión; un tipo desconocido se salta.

| Tipo | Sentido | Carga |
| --- | --- | --- |
| 0x01 | iPhone → Mac | Una escritura de `command`, igual que por Bluetooth |
| 0x02 | Mac → iPhone | `status` (8 bytes) |
| 0x03 | Mac → iPhone | `targets`: un solo registro, el de `0xFD` |
| 0x04 | Mac → iPhone | `focus`: `[0xFD, nombre UTF-8]` |
| 0x05 | Mac → iPhone | `data`: `[0xFD, seq, JSON]`; por TCP el JSON va entero en un trozo (`seq` `0x80`) |
| 0x10 | Ambos, solo al emparejar | Clave pública X25519 (32) y el nombre del equipo, UTF-8 |

**Cifrado.** Toda conexión es TLS 1.2 con clave precompartida (`TLS_PSK_WITH_AES_128_GCM_SHA256`). Al emparejar, la clave sale del código de 6 cifras del Mac (HMAC-SHA256 de "VozKey pairing" con el código; identidad `vozkey-pair`); el iPhone manda su trama 0x10, el Mac contesta con la suya y los dos guardan la clave del enlace: HKDF-SHA256 del secreto X25519, con el código de sal y "VozKey link" más las dos claves públicas (la del iPhone primero) de info. Después cada conexión usa esa clave (identidad `vozkey`). Un código mal escrito o una clave distinta fallan en el saludo TLS y nada llega a teclear. Tres códigos mal escritos cierran el emparejamiento, que dura 120 s. Un iPhone nuevo sustituye al emparejado.

**Qué hace con cada escritura.** Como la placa, salvo lo que solo hace la placa:

- TEXT: junta los trozos como la placa y teclea el mensaje como Unicode (`CGEventKeyboardSetUnicodeString`), sin distribución; cada salto de línea es un Retorno. Con el modo chat, Enter antes y después. Manda `status` con el bit «escribiendo» antes y sin él al acabar, así el iPhone sabe cuándo terminó.
- KEY, KEY_COMBO y MEDIA a `0xFD` o `0xFF`: las teclas del Mac con sus modificadores (los de cada lado cuentan igual) y las teclas multimedia. Otro hueco no es este Mac y se ignora.
- HOST_ACTION a `0xFD` o `0xFF`: la misma acción que llega por `action` o por USB; Actualizar contesta con `data`.
- SET_TARGET acepta `0xFD` y `0xFF` y siempre contesta con `status`. SET_CHAT_MODE, SET_NAME y SET_ICON de `0xFD` se guardan en el Mac y vuelven en `targets`.
- MANDO, SET_MANDO, WAKE, SET_WAKE_ONLY, PAIR_NEW, OPEN_PAIRING, FORGET y SET_LAYOUT se ignoran: no hay Mando, ni huecos, ni distribución. El iPhone lo dice en palabras.

`status` lleva la versión `3`, el destino activo (`0xFD` o `0xFF`), ningún hueco ni USB, batería desconocida y en el byte 4 el bit 0 (escribiendo) y el bit 4 (push to talk del atajo del Mac).

**Con placa.** El iPhone usa el Mac por la red solo mientras no hay placa lista ni Placa simulada. Cuando la placa conecta, todo vuelve a ella; el Mac sigue conectado pero sus mensajes no se publican. Cuando la placa se va, el iPhone vuelve a mostrar lo último que mandó el Mac.
