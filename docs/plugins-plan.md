# Plan: plugins y almacenamiento

Decisiones en `docs/adr/0003-plugins-compilados-con-protocolos.md` y `docs/adr/0004-almacenamiento-app-group-keychain.md`. Término en `GLOSSARY.md`: **Plugin**.

## Fase 1: Almacenamiento
1. `SettingsStorage` y `StorageKey<T>` con versión y migración. Tests con un suite en memoria.
2. App Group en `project.yml` (app y extensión), firma y migración desde `UserDefaults.standard`.
3. Pasar todos los stores a `SettingsStorage`, incluidos `FocusProfiles`, `PushToTalk` y `VozKeyLink`.
4. `SecretStore` sobre Keychain.
5. Historial en archivo con escritura incremental.
6. Caché de huecos por placa y restauración en una placa nueva.
7. Exportar e importar `.vozkey`.

## Fase 2: Infraestructura de plugins
1. `VozKeyPlugin` y los protocolos de capacidad, `PluginContext`, `PluginRegistry` y `PluginStore`.
2. `case plugin` en `VoiceCommand` y `PadAction`; derivación desde `CommandRunner` y `PadRunner`.
3. Reconocimiento con prioridad Atajos > integrados > plugins, y aviso de choques.
4. Timeout de 5 s, captura de errores e Historial.
5. Pantalla «Plugins» en Ajustes: interruptor, ajustes del plugin y «Olvidar cuenta». Flujo de Maestro.
6. `Speaker` sobre `AVSpeechSynthesizer`; `speak` para el dictado antes de hablar.

## Fase 3: Plugin «Respuesta hablada»
Valida `speak` sin OAuth: por ejemplo, «qué hora es» o leer el resultado de un comando.

## Fase 3b: Atajos con Pasos (antes de Spotify)
Un Atajo pasa de tener teclas (`[KeyCombo]`) a tener Pasos. No hay un concepto «macro» aparte.
1. Modelo `Paso`: teclas, texto fijo, texto dictado, acción del pad (copiada, no referenciada), Comando de voz (incluido «cambiar a», que puede llevar los Pasos siguientes a otro Ordenador; al terminar no vuelve al destino original) y espera (máx. ~10 s). Migrar los Atajos guardados con `StorageKey` y probar que los antiguos cargan igual.
2. Runner: ejecuta los Pasos en orden. Si uno falla, para y lo anota en el Historial.
3. Editor de Pasos: añadir, reordenar, elegir el tipo y «copiar desde un botón del pad». Flujo de Maestro.
4. `PadAction` que lanza un Atajo, para usarlo desde el pad.

## Fase 4: Plugin Spotify (Premium)
1. App en el dashboard de Spotify; el client ID va en la configuración, no en el código.
2. OAuth PKCE con `ASWebAuthenticationSession`, sin servidor; tokens en `SecretStore` y su renovación.
3. Comandos: play/pausa, siguiente, anterior, «pon X», «me gusta» y «qué suena» (responde con `speak`).
4. Botones del pad equivalentes.
5. Prueba en el teléfono con `scripts/device-run.sh`.

## Fase 5: Plugin hc (herdr-core)
La lógica vive solo en el iPhone: `iPhone ─SSH (LAN o Tailscale)─▶ hc connect` (JSON-RPC 2.0, un mensaje por línea). Ni Herdr ni hc abren puertos de red; SSH es su vía remota oficial. Un solo core (el del Mac), que ya agrupa las otras máquinas.
1. Prototipo: Citadel (SwiftNIO SSH) abre `hc connect` contra el Mac y recibe `hello` y `terminal.list`.
2. Clave Ed25519 generada en el iPhone y guardada en `SecretStore`; la pantalla muestra la clave pública para pegarla en `authorized_keys`. En el Mac se activa «Inicio de sesión remoto».
3. Cliente JSON-RPC con tipos sacados de `hc schema` (OpenRPC).
4. Lista de Agentes por máquina y `where`.
5. «Dile a <terminal> …» → `terminal.send`; «para» → `terminal.interrupt`.
6. Leer la última respuesta → `terminal.read` + `speak`.
7. Avisos por voz con `events.subscribe` (`done`, `blocked`, `error`) mientras la app está activa.
Para más adelante: `terminal.run`, el visor en vivo (`terminal.attach`) y `doc.get/set`.
