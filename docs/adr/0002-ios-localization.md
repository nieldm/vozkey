# Localizar la app iOS en español e inglés con String Catalogs

**Estado:** aceptada el 20 de diciembre de 2026.

## Contexto

La app iOS tiene texto visible en vistas SwiftUI, modelos que construyen errores y estados, comandos hablados, la Actividad en vivo y las descripciones de permisos. El proyecto declara español como único idioma. Parte del texto que parece interfaz es en realidad texto del usuario, nombres de apps/dispositivos o etiquetas de teclas y hardware.

La búsqueda inicial halló 692 literales candidatos en Swift. Ese total es una cota de búsqueda, no el número de cadenas que deben traducirse: contiene texto funcional, ejemplos, datos persistidos, nombres técnicos y literales de tests.

## Decisión

- Soportar español e inglés. El español es el idioma fuente; iOS decide el idioma de la interfaz.
- Usar un catálogo `Localizable.xcstrings` en `Shared`, compilado por la app y la extensión de Actividad en vivo.
- Localizar todos los textos propios que ve o escucha la persona: interfaz, accesibilidad, errores, permisos y Actividad en vivo.
- Mantener como están las frases de dictado del usuario, nombres de apps y equipos, texto dictado, identificadores, protocolos, nombres de producto/modelos y etiquetas de teclas que deban coincidir con el host.
- Traducir los comandos integrados y sus descripciones a español e inglés. En modo de dictado Automático, reconocer las variantes de ambos idiomas. Conservar frases personalizadas y añadir las variantes inglesas predeterminadas sin reemplazar lo guardado.
- Elegir los prompts predeterminados localizados por el idioma principal de dictado; en Automático, pedir al modelo que mantenga el idioma del texto. No sustituir prompts editados por la persona.
- Mantener en un issue separado la configuración de todos los prompts predeterminados ([#48](https://github.com/nieldm/vozkey/issues/48)).

## Consecuencias

- Los textos generados en modelos Swift deben usar recursos localizables en vez de construir `String` en español.
- Los valores de privacidad se localizan con `InfoPlist.strings`; `project.yml` sigue siendo la fuente del plist base.
- Los flujos de Maestro que afirman texto visible deben ejecutar en español o incluir casos para ambos idiomas.
- Las etiquetas de teclas y del mando se revisan una a una: los grupos y explicaciones se localizan; los nombres grabados de teclas y controles se mantienen si describen el valor que recibe el host.
- Cambiar la localización no debe migrar ni reescribir datos personalizados almacenados en `UserDefaults`.

## Revisión tras #51 ([#52](https://github.com/nieldm/vozkey/issues/52))

- **Board no conoce texto de interfaz.** Expone casos (`VozKeyLink.LinkError`, `HIDKey.Group`) e ids; `Text/BoardText.swift`, en Features, pone las palabras. El Registro de la Placa simulada anota en notación de protocolo («all: Enter», «Mac: openApp «Safari»»), como ya hacía con `TEXT` o `KEY_COMBO`.
- **Los nombres sembrados se quedan en el idioma del primer arranque.** Los botones por defecto del Panel, la página «Panel», la disposición «Principal» y «Copia de…» se guardan traducidos la primera vez y no siguen al idioma de la app si cambia después. Son datos que la persona renombra y edita, como cualquier otro; traducirlos al mostrarlos obligaría a distinguir un nombre por defecto de uno escrito igual a mano. Se acepta.
- **Las frases de los comandos viven en un `CommandLexicon`** con la gramática de «cambiar a» / «switch to» y de los destinos («hueco dos», «slot two», artículos). Se construye entero a partir del idioma de dictado, y por defecto sigue el de Ajustes: nadie se queda en español por olvidar un parámetro.
- **Las frases inglesas son una lista editable más.** Español usa las españolas, Inglés solo las inglesas y Automático las dos. Vaciar una lista desactiva el comando en ese idioma, así que «cancel» o «clear» se pueden quitar del Automático. La pantalla de comandos muestra las del idioma de dictado.
- **«Original» es `nil`.** Un prompt sin editar no se guarda: se usa el predeterminado del idioma de dictado. Al arrancar, un prompt guardado que coincide con un predeterminado pasa a `nil`.

## Referencias

- [Inventario de localización iOS](../design/ios-localization-inventory.md)
- [Issue 48: prompts configurables](https://github.com/nieldm/vozkey/issues/48)
