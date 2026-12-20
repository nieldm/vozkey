# Cliente Android en las Quest: qué ve un servicio de accesibilidad

Prueba del 20-12-2026 en unas Meta Quest 3, con un APK mínimo que solo tenía un AccessibilityService (`typeWindowStateChanged|typeWindowsChanged`, `canRetrieveWindowContent`, `canRequestFilterKeyEvents`). Se activó por ADB (`settings put secure enabled_accessibility_services`) y Horizon OS lo enlazó sin quejarse.

## Qué funciona

- **App en foco.** Cada cambio de app llega como `TYPE_WINDOW_STATE_CHANGED` con el paquete y la actividad: `com.oculus.browser`, `com.tailscale.ipn`, `com.oculus.panelapp.settings`…
- **Varios paneles a la vez.** `getWindows()` lista todos los paneles abiertos con su título ("Browser", "Tailscale", "Pantalla virtual", "Configuración") y marca el que tiene el foco. Al tocar otro panel con el mando, la marca se mueve. Con esto se puede saber la app en foco y también la lista de Apps abiertas.

- **Teclas del teclado VozKey.** Mientras se dictaba al navegador, `onKeyEvent` recibió todas las teclas del dispositivo "VozKey Keyboard", al pulsar y al soltar, con sus modificadores (314 eventos en una frase). Las teclas inyectadas con `input keyevent` no llegan, pero las de un teclado Bluetooth real sí. Como el servicio puede consumir una tecla, un push to talk en las gafas puede salir de una tecla que la placa mande y que el servicio no deje pasar a la app.

## Ruido que filtrar

El shell (`com.oculus.vrshell`, `com.oculus.systemux`, `com.meta.systemui`) también genera eventos: el inicio, la barra de tareas, los toasts y el teclado del sistema (`SoftInputWindow`). Un cliente tiene que ignorarlos y quedarse con la última app de usuario que tuvo el foco.

## Conclusión

Un cliente Android para las Quest puede dar la app en foco (`focus`) y las Apps abiertas (`data`). También puede hacer push to talk con una tecla del teclado VozKey. Falta comprobar si las acciones (`action`) pueden poner delante un panel que ya está abierto, y no solo abrir la app.
