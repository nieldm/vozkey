# Plugins compilados en la app detrás de protocolos

**Estado:** aceptada el 21 de diciembre de 2026.

## Contexto

Queremos añadir funciones como Spotify o respuestas habladas sin tocar el dictado, el pad ni la placa cada vez. `VoiceCommand` y `PadAction` son enums cerrados que `CommandRunner` y `PadRunner` resuelven con `switch`. iOS no permite descargar y ejecutar código nuevo. Un formato declarativo (JSON con frases y llamadas HTTP) no puede expresar OAuth, audio ni lógica propia.

## Decisión

- Un Plugin es código compilado en la app que cumple `VozKeyPlugin` (id, nombre, `activate(context:)`, `deactivate()`) y adopta solo las capacidades que necesita: `ProvidesVoiceCommands`, `ProvidesPadActions`, `ProvidesSettings` y `HandlesActions`.
- Los plugins se registran en `PluginRegistry`, y `PluginStore` guarda cuáles están activos (de forma global, no por Perfil de foco).
- El único cambio en el código existente es un caso `plugin(PluginID, PluginActionID, args)` en `VoiceCommand` y en `PadAction`. Los runners lo pasan al registro sin conocer al plugin.
- El plugin no ve `VozKeyLink`. Recibe un `PluginContext` con salidas acotadas (`type`, `speak`, `show`), un `SettingsStorage` y un `SecretStore`, cada uno con su espacio de nombres.
- El registro atrapa los errores y aplica un timeout de 5 s. Los fallos aparecen en el Historial sin bloquear el dictado ni la placa.
- Si una frase choca, la prioridad es: Atajos > comandos integrados > plugins (un Atajo ya ganaba a un comando integrado antes de los plugins). Las frases de un plugin se declaran por `CommandLexicon` (español e inglés). El plugin trae solo las originales: el usuario las edita en Ajustes › Plugins con el mismo editor que los comandos integrados, se guardan en el espacio del plugin («plugin.<id>.voiceCommands») y «Olvidar cuenta» o «Restaurar» vuelven a las originales.
- Un plugin desactivado deja de reconocer sus frases. Sus botones del pad se quedan, atenuados. Sus datos se conservan hasta que el usuario pulse «Olvidar cuenta».

## Consecuencias

- Un plugin nuevo exige una versión nueva de la app. No hay plugins de terceros.
- Si más adelante hacen falta plugins sin recompilar, se pueden añadir como un plugin declarativo («Webhooks») encima de estos protocolos.
