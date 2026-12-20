# Inventario de texto localizable en iOS

**Estado:** inventario de implementación; revisado el 20 de diciembre de 2026.

## Alcance

Incluir las cadenas escritas por VozKey que se muestran en iPhone, se anuncian a VoiceOver o explican permisos y estados. Excluir contenido dictado, nombres aportados por el usuario o por el host, nombres propios de productos/modelos, identificadores, datos de protocolo y códigos de tecla.

El recuento inicial de 692 literales en Swift solo sirvió para encontrar zonas de texto. No debe usarse como recuento final de claves: incluye frases de ejemplo, strings de lógica, tests y valores técnicos.

## Zonas encontradas

| Área | Archivos principales | Trabajo de localización |
|---|---|---|
| Navegación, dictado, pegado y estados del micrófono | `VozKey/App/*.swift`, `VozKey/Dictation/Dictation.swift`, `TranscriptView.swift`, `CorrectionSheet.swift` | Etiquetas, instrucciones, errores, estados, diálogo y accesibilidad |
| Destinos y enlaces | `VozKey/Targets/*.swift`, `VozKey/Board/VozKeyLink.swift` | Estados de conexión, emparejamiento, mensajes de error, botones y descripciones accesibles |
| Pad, apps, ventanas y Mando | `VozKey/Pad/*.swift`, `VozKey/Board/Mando.swift` | Navegación y explicaciones; conservar nombres recibidos del ordenador y etiquetas canónicas del Mando |
| Ajustes y modelos de dictado | `VozKey/Settings/*.swift`, `VozKey/Dictation/SpeechLanguage.swift`, `SpeechModel.swift`, `ModelLibrary.swift` | Opciones, descripciones, unidades y errores; no traducir marcas ni identificadores de modelo |
| Atajos, teclas y abreviaturas | `VozKey/Shortcuts/*.swift`, `VozKey/Board/KeyCombo.swift` | Editor, grupos y ayudas; conservar frases/abreviaturas propias y nombres de tecla que reflejan la entrada real |
| Destinos y foco | `VozKey/Targets/FocusProfiles.swift`, `StatusCard.swift`, `ActiveTargetDisplay.swift` | Estados y texto del interfaz; mantener nombres de apps/equipos configurados por la persona |
| Dictado y comandos de voz | `VozKey/Dictation/VoiceCommandPhrases.swift`, `VoiceCommand.swift`, `CommandRunner.swift` | Localizar nombres y explicaciones visibles; mantener tablas de frases separadas por idioma y reconocer español/inglés en Automático |
| Pulido y respuestas | `VozKey/Dictation/PostProcessor.swift`, `PostProcessor+Answer.swift`, `Settings/PolishSettingsView.swift`, `SpeechLanguage.swift` | Elegir prompts integrados por idioma de dictado; preservar prompts guardados editados por el usuario |
| Actividad en vivo | `LiveActivity/DictationLiveActivity.swift` y `Shared/DictationActivity.swift` | Localizar estados producidos por VozKey; conservar transcripción, mensaje recibido y nombre del destino |
| Privacidad y nombre de app | `VozKey/Info.plist`, `ios-app/project.yml` | Localizar micrófono, voz y Bluetooth con `InfoPlist.strings`; conservar VozKey como marca |
| UI automatizada | `ios-app/maestro/*.yaml` | Las aserciones de texto deben declarar el locale o cubrir español e inglés; selectores de accesibilidad permanecen estables |

## Cadenas que requieren criterio

- Los ejemplos `cerrar app`, `mi email`, nombres de juegos y apps pueden ser ejemplos escritos por VozKey o valores iniciales persistidos. Traducir los ejemplos visibles; no mutar los valores de una persona ya instalada.
- Los nombres de teclas y botones (por ejemplo, `Enter`, `Esc`, `LB`, `RB`) pueden tener que coincidir con el host físico. Localizar los grupos, instrucciones y nombres explicativos; preservar los nombres HID reconocibles.
- Los valores de salida de comandos y errores viajan también por estado compartido con la Actividad en vivo. La fuente del texto visible debe localizarse en el bundle donde se renderiza.
- La interfaz sigue el idioma de iOS, pero idioma de dictado y comandos siguen `SpeechLanguage`; no mezclar los dos criterios.
- Las claves usadas por `accessibilityIdentifier` y pruebas de UI no se traducen.

## Verificación de cobertura al terminar

1. Buscar literales españoles restantes en `ios-app/VozKey`, `ios-app/Shared` y `ios-app/LiveActivity`, excluyendo comentarios, protocolos, datos de usuario y strings documentados arriba como técnicos.
2. Revisar todas las claves del catálogo para que tengan español e inglés, formato/plurales correctos y sin marcadores de formato perdidos.
3. Comprobar `InfoPlist.strings`, la Actividad en vivo, las etiquetas VoiceOver y los estados de error en ambos idiomas.
4. Mantener pruebas de comando para español, inglés, Automático y frases personalizadas guardadas.
