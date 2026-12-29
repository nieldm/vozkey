# ios-app

App SwiftUI (iOS 27, Swift 6) que dicta, aplica comandos, atajos, abreviaturas y pulido, y envía a la placa por Bluetooth LE. Incluye la extensión de Live Activity.

## Compilar

```sh
../scripts/build-onnxruntime.sh  # ONNX Runtime para iOS, una vez (~15 min); lo enlaza en Vendor/
xcodegen generate           # genera VozKey.xcodeproj a partir de project.yml
open VozKey.xcodeproj       # o: xcodebuild -scheme VozKey -destination 'platform=iOS,id=<UDID>' build
```

Pon tu equipo de firma en `project.yml` (`DEVELOPMENT_TEAM`). La primera vez, confía en el perfil de desarrollador en el iPhone.

## Tests

```sh
xcodebuild test -scheme VozKey -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Código

- `VozKeyLink.swift`: CoreBluetooth, conexión con la placa y troceado del texto.
- `Protocol.swift`: codificación de los mensajes (ver `../docs/protocol.md`).
- `Dictation.swift`: SpeechAnalyzer y detección de comandos al final de cada tramo.
- `VoiceCommand.swift`: comandos y cadenas de comandos, y resaltado.
- `Shortcuts.swift` y `ShortcutsView.swift`: atajos con pasos y variantes por destino.
- `Abbreviations.swift` y `CorrectionSheet.swift`: abreviaturas y correcciones.
- `PostProcessor.swift`: pulido con Foundation Models y sus salvaguardas.
- `DictationActivity.swift` y `LiveActivity/`: Live Activity.
- `TargetsView.swift` y `PasteView.swift`: destinos y pegar texto.
