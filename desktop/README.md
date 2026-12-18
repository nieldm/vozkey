# Clientes de escritorio

Opcionales. Dan push to talk y la app en foco. Usan la conexión Bluetooth de teclado que el equipo ya tiene con la placa y escriben en la característica `host` (ver [`../docs/protocol.md`](../docs/protocol.md)). En el iPhone, VozKey tiene que estar delante con push to talk activado (☰ → Ajustes → Push to talk, activado por defecto).

## Mac: app de barra de menús

```sh
cd desktop/mac
xcodegen generate
xcodebuild -project VozKeyMac.xcodeproj -scheme VozKeyMac -configuration Release -derivedDataPath build
open build/Build/Products/Release/VozKeyMac.app
```

O todo en uno, cerrando la app abierta y reemplazándola en /Applications: `scripts/mac-run.sh`.

La primera vez pide permiso de Bluetooth. El icono del micrófono en la barra de menús abre el panel:

- Atajo global de push to talk: ⌃⌥Espacio, F13, ⌥F5 o ⌥º. No necesita permisos de accesibilidad.
- Modo: mantener pulsado, o pulsar para empezar y otra vez para parar.
- App en foco, que se manda cada vez que cambias de app.
- Abrir al iniciar sesión.

Para scripts hay también una herramienta de línea de comandos:

```sh
swiftc -O desktop/mac/ptt.swift -o /tmp/vozkey-ptt
/tmp/vozkey-ptt on    # empieza a dictar
/tmp/vozkey-ptt off   # para y envía
/tmp/vozkey-ptt       # Enter alterna push to talk
```

## Steam Deck: plugin de Decky Loader

Necesita [Decky Loader](https://decky.xyz) y SSH en la Deck.

```sh
cd desktop/decky && npm install
./install.sh steamdeck   # compila, copia por SSH y reinicia Decky (pide la contraseña de sudo)
```

En el menú ··· → VozKey:

- Push to talk con R4 por defecto. «Asignar botón» espera la siguiente pulsación. «Volver a R4».
- Activar o desactivar.
- App en foco: el juego que Steam tiene delante, o «Steam» si no hay ninguno.

El backend lee el mando por hidraw (28de:1205, interfaz 2), así funciona también dentro de los juegos, y escribe en la placa con `busctl` sobre BlueZ, sin dependencias de Python. Tests: `npm test`.
