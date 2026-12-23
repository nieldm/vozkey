# Siri, botón de acción y Centro de control (#58)

## Fase 1 (hecha)

`DictateIntent` (`ios-app/Shared/DictateIntent.swift`) abre VozKey (`openAppWhenRun`) y empieza a grabar como si se tocara el micro. Se para igual que un dictado normal.

- **Frases** (`VozKeyShortcuts`): «Dictar en VozKey», «Dicta con VozKey», «Escribe con VozKey», «Graba con VozKey», «Llama a VozKey» y «Abre VozKey y graba», por si Siri toma «Llama a» por una llamada de teléfono. Con hueco: «Dicta en <hueco> con VozKey» y «Escribe en <hueco> con VozKey».
- **Hueco por voz**: `TargetEntity` y `TargetEntityQuery` leen la lista `VoiceTargets` del App Group, que la app escribe cuando cambian los huecos (emparejados y USB) y avisa a Siri con `updateAppShortcutParameters()`. Con hueco, la app lo elige con `TargetSwitch` antes de grabar; sin él, graba en el activo. Sin placa conectada graba sin cambiar de hueco.
- **Control** (`DictateControl` en la extensión LiveActivity): el mismo intent desde el Centro de control, la pantalla bloqueada o el botón de acción.

Límites de Siri: cada frase lleva el nombre de la app; una frase admite un solo parámetro, y los valores del parámetro son los nombres que la app dio en la última `updateAppShortcutParameters()`, así que un hueco renombrado se entiende tras abrir la app. Por comprobar en el iPhone: cómo entiende Siri «VozKey» en español («Voz Key», «Bosky») y si «Llama a VozKey» abre Teléfono.

## Fase 2 (por investigar): grabar sin abrir la app

Pregunta: ¿puede el intent arrancar el micrófono con la app en segundo plano, dado `audio` en `UIBackgroundModes` y la Live Activity?

Conclusión, sin medir todavía (fuentes en `push-to-talk.md`): no de forma fiable.

- `audio` mantiene una grabación ya empezada, pero activar la sesión para grabar desde segundo plano falla (`!rec`, 561145187).
- La vía oficial es `AudioRecordingIntent` (iOS 18), que exige mostrar una Live Activity mientras graba. Según DTS, la sesión tiene que empezar con la app en primer plano; hay informes de fallo `561015905` con la pantalla bloqueada.
- La Live Activity no da tiempo de ejecución ni permiso de micrófono.

Lo que queda por probar en el iPhone:

1. `DictateIntent` como `AudioRecordingIntent` sin `openAppWhenRun`, arrancando la Live Activity en `perform`: ¿graba con la app suspendida y con la pantalla bloqueada?
2. Con «Mantener micrófono activo» (push to talk) la sesión ya está abierta: el intent solo arranca el reconocedor, que no es «empezar a grabar». Debería funcionar sin abrir la app.
3. Si 1 falla, `ForegroundContinuableIntent` para pedir abrir la app solo cuando haga falta.
