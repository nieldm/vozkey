# ESP32 iPhone Agent y VozKey: comparación funcional

**Revisado:** 19 de diciembre de 2026  
**Estado:** análisis; no implica cambios de producto aprobados.

## Tema principal

Los dos proyectos comparten el uso de una placa y de HID, pero resuelven problemas distintos:

- **VozKey:** el iPhone convierte voz y acciones del panel en entrada para ordenadores: teclado, Mando y acciones de clientes de escritorio.
- **ESP32 iPhone Agent (Manina AI):** una placa recibe la pantalla de un teléfono y actúa como ratón/teclado; una app usa visión y modelos para controlar ese teléfono.

No son reemplazos directos. El solapamiento técnico principal está en HID, captura de pantalla y la posibilidad de cerrar el ciclo observando el resultado de una acción.

## Comparación

| Área | VozKey | ESP32 iPhone Agent | Lectura crítica |
|---|---|---|---|
| Uso principal | Dictado, atajos y panel del iPhone para Mac, Steam Deck y otros destinos HID | Automatización visual de iPhone y Android | Cada uno es claramente mejor en su propio objetivo. |
| Entrada de texto | Dictado, comandos de voz, abreviaturas, correcciones y atajos por destino | Escritura como una acción de agente visual | VozKey tiene un flujo de escritura mucho más especializado y determinista. |
| Destinos | Hasta cuatro destinos Bluetooth y un destino USB; layouts por destino, broadcast y Mando dirigido a un destino | Control de un teléfono por USB o Bluetooth HID | VozKey modela mejor varios ordenadores; el otro se centra en un dispositivo móvil. |
| Entrada visual | No hay captura de pantalla en el código actual | AirPlay de iPhone/iPad al ESP32; la placa reenvía vídeo H.264 a la app | El otro tiene observación y verificación visual que VozKey aún no ofrece. |
| Automatización | Órdenes explícitas: teclas, acciones del panel, push to talk y acciones del cliente | Planner/actor con modelos visuales; comandos CLI y MCP | La automatización visual es más flexible, pero sus decisiones dependen de interpretación probabilística. |
| Clientes | App Mac y plugin Decky para funciones de escritorio | App móvil, Android, CLI, MCP e integraciones de agentes | El otro expone más interfaces para agentes; VozKey tiene más integración con el uso de voz y el escritorio. |
| Dependencias | Flujo principal local en el iPhone y en la placa; clientes opcionales para funciones avanzadas | Captura AirPlay, AssistiveTouch, app, red y modelo de visión | La amplitud visual del otro aumenta instalación, conectividad y superficie de fallos. |

## Evidencias en VozKey

- [README del proyecto](../../README.md): dictado, comandos, atajos, destinos, panel y clientes.
- [Protocolo de la placa](../protocol.md): informes HID, destino USB, canal cliente, acciones y datos.
- [Arquitectura iOS](../../ios-app/ARCHITECTURE.md): capas, Board, runners y reglas de dependencias.
- [Cliente de escritorio](../../desktop/README.md): cliente Mac y plugin Decky.
- La captura visual y el ratón HID no existen todavía en la implementación revisada; son propuestas de esta conversación.

## Evidencias externas

El README del otro proyecto describe HID USB/Bluetooth, captura AirPlay, planner/actor, replay, Android y MCP/CLI. También enumera límites: la fuente AirPlay es iPhone/iPad, hasta 480×1040 y 5 fps según esa documentación; algunas pantallas sensibles o DRM no se reflejan y el teléfono debe permanecer desbloqueado. Son afirmaciones del propio proyecto, no mediciones independientes.

- [README ESP32 iPhone Agent](https://github.com/onehumanbeing/esp32-iphone-agent/blob/main/README.md)
- [Protocolo BLE del proyecto](https://github.com/onehumanbeing/esp32-iphone-agent/blob/main/docs/ble-protocol.md)
- [Modo HID Bluetooth](https://github.com/onehumanbeing/esp32-iphone-agent/blob/main/docs/bluetooth-hid.md)

## Recomendaciones

1. Mantener el alcance de VozKey centrado en dictado y control explícito del ordenador.
2. Aprovechar del otro proyecto las ideas de capturas bajo demanda, resultados reproducibles y salidas con nivel de confianza; no copiar su agente móvil como si fuera una extensión del producto actual.
3. Si VozKey añade visión, mantener captura, transporte, vista previa y selección del proveedor de visión desacoplados.
4. Probar primero con capturas reales de Mac y Deck. El benchmark de interfaces móviles no demuestra precisión en juegos ni en las pantallas de SteamOS.

## Preguntas abiertas

- ¿La captura visual se limitará al Mac conectado por USB, y la Deck tendrá una condición equivalente basada en conexión BLE y Wi-Fi?
- ¿Qué acciones visuales podrá ejecutar el sistema automáticamente y cuáles requerirán confirmación humana?

