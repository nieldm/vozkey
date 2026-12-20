# Cliente Android en las Quest: qué ve un servicio de accesibilidad

Prueba del 20-12-2026 en unas Meta Quest 3, con un APK mínimo que solo tenía un AccessibilityService (`typeWindowStateChanged|typeWindowsChanged`, `canRetrieveWindowContent`, `canRequestFilterKeyEvents`). Se activó por ADB (`settings put secure enabled_accessibility_services`) y Horizon OS lo enlazó sin quejarse.

## Qué funciona

- **App en foco.** Cada cambio de app llega como `TYPE_WINDOW_STATE_CHANGED` con el paquete y la actividad: `com.oculus.browser`, `com.tailscale.ipn`, `com.oculus.panelapp.settings`…
- **Varios paneles a la vez.** `getWindows()` lista todos los paneles abiertos con su título ("Browser", "Tailscale", "Pantalla virtual", "Configuración") y marca el que tiene el foco. Al tocar otro panel con el mando, la marca se mueve. Con esto se puede saber la app en foco y también la lista de Apps abiertas.

## Qué no funciona

- **Teclas.** `onKeyEvent` solo recibió el botón de encendido de las gafas. No le llegó ninguna tecla del teclado VozKey mientras se dictaba al navegador, ni las inyectadas con `input keyevent`. Un push to talk que se dispare desde una tecla en las Quest no puede salir de aquí.

## Ruido que filtrar

El shell (`com.oculus.vrshell`, `com.oculus.systemux`, `com.meta.systemui`) también genera eventos: el inicio, la barra de tareas, los toasts y el teclado del sistema (`SoftInputWindow`). Un cliente tiene que ignorarlos y quedarse con la última app de usuario que tuvo el foco.

## Conclusión

Un cliente Android para las Quest puede dar la app en foco (`focus`) y las Apps abiertas (`data`). El push to talk desde las gafas queda fuera. Falta comprobar si las acciones (`action`) pueden poner delante un panel que ya está abierto, y no solo abrir la app.
