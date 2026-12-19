# Modelos visuales especializados para VozKey

**Revisado:** 19 de diciembre de 2026  
**Estado:** investigación; proveedor/modelo no seleccionado.

## Tema principal

El repo ESP32 iPhone Agent menciona Manina‑4B‑HD y Manina‑4B‑Lite, modelos especializados en localizar controles gráficos desde píxeles. Podrían ayudar a identificar un elemento en una captura de Mac/Deck, pero no son una función plug-and-play para VozKey ni sustituyen un agente planificador general.

## Modelos y capacidades

| Variante | Entrada y salida | Distribución | Uso posible en VozKey |
|---|---|---|---|
| **Manina‑4B‑HD‑1.0** | Captura + descripción → presencia, caja, punto y confianza de localización | Pesos descargables; localiza, no propone una secuencia completa de acciones | Experimento local de localizar y resaltar objetivos. |
| **Manina‑4B‑Lite‑1.0** | `/v1/locate`: localiza; `/v1/act`: propone la siguiente acción móvil con contexto de plan/historial | API hospedada de pago | Probar localización bajo demanda; `act` está orientado a acciones de teléfono, no a ejecutar directamente acciones de escritorio de VozKey. |
| **Planner de Manina** | Descompone una tarea en pasos y puede decidir texto/app | Parte del producto Manina, no el localizador HD | No es necesario para una prueba de “encuentra este control”. |

El HD predice coordenadas de la imagen recibida. Lite declara soporte para capturas iPhone/Android y sus acciones son TAP, SWIPE, TYPE, KEY, BACK, HOME, OPEN, WAIT y DONE. VozKey tendría que mapear una localización a una acción HID o a una API de cliente; el ratón relativo necesita además posición/calibración del cursor.

## Evidencias y límites de los resultados

El paper de Manina‑4B‑HD reporta 96,81 % en ScreenSpot‑v2 móvil (485/501); reporta 94,91 % en la partición de escritorio y 90,62 % en web con una de sus métricas. El propio paper también reporta que HD más GPT‑4o completó el 26,3 % de 133 tareas iOSWorld de extremo a extremo. Son resultados de autor en benchmarks específicos, no garantía de clic correcto en SteamOS, juegos o cualquier app de Mac.

- [Paper arXiv 2612.00985](https://arxiv.org/abs/2612.00985)
- [Ficha HD, capacidades y requisitos](https://manina.ai/docs/model-hd)
- [Ficha de API y precios](https://manina.ai/docs/models)
- [API Locate/Act](https://manina.ai/llm/docs)
- [Phone-use API, precio y política declarada de retención](https://manina.ai/llm/phone-use-api)
- [README del ESP32 iPhone Agent](https://github.com/onehumanbeing/esp32-iphone-agent/blob/main/README.md)

## Coste, licencia y ejecución

### HD

- Los pesos HD se descargan y la inferencia local no cobra por llamada.
- La licencia publicada, Manina Research License 1.0, limita su uso a investigación no comercial; no se debe integrar en una distribución comercial de VozKey sin autorización/licencia distinta.
- La guía de modelo describe Python, PyTorch/Transformers y alrededor de 9 GB de VRAM para CUDA en bfloat16; MPS/CPU se describen con float32. No parece viable ejecutar esta implementación tal cual en el iPhone.
- Aunque el modelo es de 4B y comparte base Qwen3.5‑4B, no es equivalente a los modelos MLX de texto que VozKey ya usa.

### Lite

- La documentación publica 0,30 USD por cada 1.000 respuestas HTTP exitosas y 0,10 USD de crédito inicial.
- El proveedor anuncia baja latencia de servidor, pero esas cifras son mediciones propias y no incluyen necesariamente captura, red, conversión y actuación de VozKey.
- La documentación del proveedor afirma que las llamadas pagadas no retienen capturas ni prompts; eso es una afirmación del proveedor, no una auditoría independiente.
- Cada llamada envía la imagen fuera de la red local. El envío al modelo necesita permiso/ruta explícitos y no debe ocurrir solo por abrir una captura.

## Relación con modelos existentes en VozKey

VozKey tiene modelos de texto para pulir dictado: Apple Foundation Models y modelos locales Qwen/Gemma mediante MLX. [PolishModel.swift](../../ios-app/VozKey/Dictation/PolishModel.swift) los carga como modelos de lenguaje; no procesa imágenes. Un proveedor visual debe ser una capacidad separada, no otra opción en el selector de pulido del dictado.

## Recomendaciones

1. No integrar un modelo visual hasta tener capturas puntuales fiables de Mac/Deck.
2. Mantener un contrato genérico de proveedor: imagen + instrucción → presencia/ubicación/confianza; añadir ejecución de acciones en una capa distinta.
3. Probar Lite `/v1/locate` con capturas reales para medir precisión y coste en nuestro dominio; dibujar el punto en pantalla antes de permitir clics.
4. Tratar HD como referencia de investigación/evaluación, no como dependencia del producto, por licencia y requisitos.
5. Si el destino es una captura de cámara del mundo real, evaluar un modelo multimodal general: los modelos GUI se especializan en controles de interfaz.
6. La salida visual nunca debería ejecutar por sí sola una acción sensible; exigir confirmación o reglas de seguridad para pagos, borrado, publicación o envío.

## Preguntas abiertas

- ¿El primer caso de uso será solo localizar/resaltar un control, o VozKey debe poder hacer clic y verificar el cambio?
- ¿Se acepta que una captura salga a una API hospedada para probar Lite, o la prueba debe ser estrictamente local?
- ¿Qué conjunto de capturas de Mac y Deck usaremos para medir precisión antes de seleccionar proveedor?
- ¿Qué umbral de confianza y confirmación humana se exigirá antes de un clic?

