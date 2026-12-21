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
3. Reconocimiento con prioridad integrados > Atajos > plugins, y aviso de choques.
4. Timeout de 5 s, captura de errores e Historial.
5. Pantalla «Plugins» en Ajustes: interruptor, ajustes del plugin y «Olvidar cuenta». Flujo de Maestro.
6. `Speaker` sobre `AVSpeechSynthesizer`; `speak` para el dictado antes de hablar.

## Fase 3: Plugin «Respuesta hablada»
Valida `speak` sin OAuth: por ejemplo, «qué hora es» o leer el resultado de un comando.

## Fase 4: Plugin Spotify (Premium)
1. App en el dashboard de Spotify; el client ID va en la configuración, no en el código.
2. OAuth PKCE con `ASWebAuthenticationSession`, sin servidor; tokens en `SecretStore` y su renovación.
3. Comandos: play/pausa, siguiente, anterior, «pon X», «me gusta» y «qué suena» (responde con `speak`).
4. Botones del pad equivalentes.
5. Prueba en el teléfono con `scripts/device-run.sh`.
