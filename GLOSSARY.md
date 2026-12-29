# VozKey

El iPhone maneja uno o más ordenadores a través de la placa VozKey: teclea, cambia de app y lanza acciones en ellos.

## Language

**Ordenador**:
Cualquier aparato que recibe el teclado de la placa, tenga o no la app de escritorio. Sin ella, como en unas gafas Meta Quest, solo recibe el texto dictado y los atajos de teclado.
_Avoid_: host, dispositivo

**App abierta**:
Una app con icono en el Dock de un ordenador, tal como la ve la página «Apps abiertas» del iPhone.
_Avoid_: proceso, aplicación en ejecución

**Ventana**:
Una ventana normal de documento de una App abierta, esté en cualquier Space, a pantalla completa o minimizada. Los paneles y las hojas no cuentan.
_Avoid_: pestaña, conexión

**Botón de app**:
Un botón del pad que pone delante una App abierta, o la abre si no lo está.
_Avoid_: atajo de app

**Botón de ventana**:
Un botón del pad que pone delante una Ventana concreta, reconocida por su app y su título exacto.
_Avoid_: atajo de ventana

**Comando de voz**:
Una frase dictada que hace algo en lugar de escribirse: «publicar», «VozKey descartar», «intro», «escape», «parar», «cambiar a» o un atajo. El Historial y la pantalla principal los muestran junto a los textos, en el orden en que se dijeron.
_Avoid_: orden, acción, macro

**Ayudante**:
Quien atiende cuando un dictado empieza por «VozKey»: contesta preguntas sobre la app y hace lo que se le pide con sus Herramientas, varias seguidas si hace falta. Pregunta antes de lo difícil de deshacer, dice cómo acabó y recuerda la conversación unos minutos. Con un modelo que no usa Herramientas, contesta y propone un solo comando.
_Avoid_: asistente, agente

**Herramienta**:
Algo que la app sabe hacer y que el Ayudante puede usar: mirar los ordenadores, escribir o pulsar teclas en uno, abrir una app, lanzar un Atajo, contratar un Agente. Los plugins añaden las suyas.
_Avoid_: tool, función, comando

**Atajo**:
Una frase dictada que ejecuta una serie de Pasos en orden. También puede ir en un botón del pad. Si un Paso falla, el Atajo se para.
_Avoid_: macro, rutina, secuencia

**Paso**:
Una acción dentro de un Atajo: teclas, texto fijo, el texto dictado, la acción de un botón del pad, un Comando de voz como «cambiar a» o una espera corta.
_Avoid_: instrucción, acción

**Atajo de push to talk**:
La combinación que, en un ordenador, empieza y para el dictado del iPhone. Es una Tecla con modificadores o un Modificador solo.
_Avoid_: hotkey, shortcut

**Tecla con modificadores**:
Un Atajo de push to talk formado por una tecla normal y cero o más modificadores, como ⌃⌥Espacio o F13.

**Modificador solo**:
Un Atajo de push to talk formado por un único modificador de un lado concreto, como el ⌥ derecho, pulsado sin otra tecla.

**Mando**:
El mando de juego que un ordenador ve conectado a través de la placa, junto al teclado. Va siempre a un único destino. Se apaga en cada destino: ese ordenador deja de verlo y solo ve el teclado.
_Avoid_: controller, gamepad, XInput

**Botón de mando**:
Un botón del pad que mantiene apretado un botón del Mando mientras el dedo sigue encima.

**Atajo de mando**:
Una frase dictada que pulsa y suelta un Botón de mando en el ordenador elegido, como «recarga» para la X.
_Avoid_: macro

**Control rápido**:
Uno de los botones de la pantalla principal junto al micrófono, como la cruz, A y B. Cada uno ejecuta un botón del pad.
_Avoid_: botón de mando, quick slot

**Combinación**:
Un conjunto con nombre que dice qué hace cada Control rápido y en qué Distribución se muestran. Se elige en el chip sobre el pad.
_Avoid_: layout, perfil

**Distribución**:
La forma de los Controles rápidos alrededor del micrófono: la cruz con A y B, o cuatro cuadrados a cada lado.
_Avoid_: layout, disposición, forma

**Destino USB**:
El ordenador enchufado por cable a la placa. Recibe lo mismo que un destino Bluetooth sin emparejarse.
_Avoid_: hueco USB

**Hueco dormido**:
Un hueco emparejado que la placa no mantiene conectado, porque ya hay 4 conectados o porque es "solo al despertar". Se despierta al elegirlo o al dictarle.
_Avoid_: hueco inactivo, desconectado

**Placa simulada**:
Una placa falsa dentro del iPhone que recibe todo lo que la app enviaría a la placa y lo anota con sus tiempos, para probar sin la placa real. Hace de placa, no de destino: tiene sus propios huecos de ejemplo.
_Avoid_: destino de pruebas, modo debug

**Sin placa**:
Cuando no hay placa, ni la real lista ni la Placa simulada, ni el Mac por la red. Lo dictado se copia al portapapeles y queda en el Historial como copiado; lo que teclea o actúa en un Ordenador no se hace y dice que necesita la placa. Cuando la placa se conecta, todo vuelve a ella sin tocar nada.
_Avoid_: modo offline, desconectado

**Mac por la red**:
La app de VozKey del Mac usada como Destino sin placa, por la wifi. Se empareja una vez con un código que muestra el Mac; luego, cuando no hay placa, lo dictado se teclea en ese Mac y se ven sus Apps abiertas y la app en foco. No tiene Mando, ni huecos, ni despertar. Cuando la placa se conecta, todo vuelve a ella.
_Avoid_: Mac remoto, servidor, modo wifi

**Idioma de la app**:
El idioma que iOS elige para las etiquetas y explicaciones de VozKey según los idiomas preferidos del sistema.
_Avoid_: idioma de dictado

**Idioma de dictado**:
El idioma configurado para reconocer la voz y seleccionar los comandos y prompts predeterminados. Puede ser Automático.
_Avoid_: idioma de la app

**Catálogo de cadenas**:
El `Localizable.xcstrings` con el texto fuente y sus traducciones para la app y la Actividad en vivo.
_Avoid_: strings sueltas

**Plugin**:
Un módulo de la app que añade Comandos de voz, botones del pad, ajustes o respuestas propias, como el de Spotify. Se registra en la app y el usuario lo activa o lo desactiva; desactivado, sus frases dejan de reconocerse.
_Avoid_: extensión, integración, add-on

**Agente**:
Un programa de IA, como Claude Code, que corre en una Terminal de hc. Tiene un estado: trabajando, inactivo, bloqueado esperando respuesta, terminado o con error.
_Avoid_: bot, asistente, pane

**Llamada**:
Una conversación por voz con un Agente, uno a uno, en una pantalla propia. Mientras dura, todo lo que se dicta va a ese Agente sin «dile a» y sin pasar por la placa; cuando termina o espera respuesta, su última respuesta se lee y el micrófono vuelve a escuchar. Una respuesta larga se lee resumida por el modelo de Pulir; «más detalle» la lee entera. Lo dicho se envía al hacer una pausa, sin «publicar». La respuesta espera a que termines de hablar. Se empieza con «Llamar» en el Agente o diciendo «llamar a <nombre>»; un Agente hecho por VozKey que terminó se retoma así, en su mismo chat. Se termina con «colgar» o con Colgar; Descartar quita lo oído sin colgar. También la hay con VozKey: «VozKey, …» la abre, o «Llamar» en su chat, y lo que se dicta va al Ayudante sin repetir el nombre. Cada Agente y VozKey guardan su conversación en un chat de «Llamadas», con una línea por Llamada; en el de VozKey también se le escribe, y contesta sin voz. El Ayudante solo recuerda los últimos minutos aunque el chat lo guarde todo.
_Avoid_: chat, sesión, modo conversación

**Terminal de hc**:
Una terminal que herdr-core mantiene viva en una máquina, con una dirección como `t12` o `work/t1`. Puede llevar dentro un Agente o un programa normal. Se le habla con «dile a <nombre> …», donde el nombre es su sitio en Herdr (`where`, como «vozkey / tab 2»), el proyecto de ese sitio, su nombre o su dirección; un hueco de la placa con ese nombre gana.
_Avoid_: sesión, pestaña, pane

**Botón físico**:
Uno de los dos pulsadores de la propia placa: el de push to talk y el de siguiente destino. No confundir con los botones del pad del iPhone.
_Avoid_: tecla, botón de la placa

**Credencial**:
Un usuario y una contraseña guardados con un nombre, como «Netflix». Se teclea en el Ordenador activo con el teclado de la placa: usuario, Tab y contraseña, o solo uno de los dos. Nunca la dicta ni la manda un Comando de voz o un Agente.
_Avoid_: password, cuenta, login

**Llavero**:
El conjunto de Credenciales guardadas en el iPhone y la pantalla donde se crean, se editan y se mandan.
_Avoid_: password manager, gestor de contraseñas, bóveda
