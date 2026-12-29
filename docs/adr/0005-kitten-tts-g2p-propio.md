# Voz Kitten: Kitten TTS 2 Nano con un G2P español propio y ONNX Runtime compilado por nosotros

**Estado:** aceptada el 29 de diciembre de 2026.

## Contexto

La app solo habla con la voz del sistema (`AVSpeechSynthesizer`). Kitten TTS 2 Nano (`KittenML/kitten-tts-2-nano`, Apache-2.0) suena más natural, pesa 17 MB por idioma en int8 y corre en CPU. Tiene cuatro voces en español: Sofia, Elena, Pablo y Mateo.

El modelo no lee texto. Lee fonemas, y en español kittenml los saca de espeak-ng, que es GPLv3. VozKey es MIT y va en la App Store, así que no puede llevar espeak-ng.

Microsoft ya no publica ONNX Runtime para iOS: el repositorio de Swift Package Manager no existe, `download.onnxruntime.ai` sirve un certificado de otro dominio y las releases de GitHub no traen binarios de iOS.

## Decisión

- **Un G2P español propio, por reglas, en Swift** (`Dictation/Spanish*.swift`). Da los mismos fonemas que kittenml con espeak-ng `es`, incluida la lectura de cifras, que espeak hace por su cuenta. Se escribió sin leer las reglas ni el código de espeak-ng: las reglas salen de la fonología del español y de comparar con lo que espeak devuelve.
- **Referencias reproducibles.** `scripts/kitten/reference.py` y `scripts/kitten/words.py` sacan, con kittenml y una revisión fija del modelo, los fonemas, los ids y las duraciones de unas 2600 entradas. Los tests comparan el G2P con ellas: las 43 frases de referencia, exactas, y las palabras, al 98 % como mínimo. En el repo solo hay datos que produce espeak, nunca su código.
- **ONNX Runtime compilado desde la etiqueta oficial de Microsoft**, solo con los operadores del modelo, con `scripts/build-onnxruntime.sh`. El resultado queda en `~/Library/Caches/vozkey/` y el proyecto lo enlaza por ruta.
- **El modelo se descarga** desde Hugging Face con `ModelLibrary`, como los de dictado, y después funciona sin conexión.
- **Kitten es una opción**, no la voz por defecto. Habla en español; en otro idioma, o si el modelo no está listo, habla la voz del sistema.

## Consecuencias

- Cuando cambie la revisión del modelo o kittenml, hay que volver a sacar las referencias y pasar los tests del G2P.
- Hay palabras que el G2P lee distinto de espeak (rutas, URLs, algunas siglas y palabras en inglés). Se aceptan mientras el porcentaje de palabras siga por encima del mínimo.
- La primera compilación de ONNX Runtime en una máquina tarda y ocupa disco. `scripts/test.sh` la lanza si falta.
- La app lleva un aviso de licencias de Kitten (Apache-2.0) y de ONNX Runtime (MIT).
