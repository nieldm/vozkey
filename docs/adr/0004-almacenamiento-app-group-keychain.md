# Almacenamiento: SettingsStorage en App Group, secretos en Keychain y huecos en caché

**Estado:** aceptada el 21 de diciembre de 2026.

## Contexto

Todo se guarda en `UserDefaults.standard` con claves sueltas y con versiones a mano. Algunos stores (`FocusProfiles`, `PushToTalk`, `VozKeyLink`) ignoran el `defaults` inyectado. El Historial se reescribe entero en cada dictado. La extensión no comparte datos con la app. Los plugins traen tokens OAuth y claves de API. Los huecos solo viven en la placa, que los envía por BLE.

## Decisión

- Un protocolo `SettingsStorage` con claves tipadas `StorageKey<T: Codable>`, que llevan su versión y su migración. Está respaldado por `UserDefaults(suiteName:)` de un **App Group** compartido con la extensión, y lo usan todos los stores.
- Los secretos van en **Keychain** a través de `SecretStore`, con `AfterFirstUnlockThisDeviceOnly`: no salen del dispositivo ni entran en el backup.
- El Historial pasa a un archivo propio en Application Support, con protección hasta el primer desbloqueo (`completeUntilFirstUserAuthentication`, no `.complete`: con `.complete` se perdería lo dictado con el móvil bloqueado) y escritura incremental. Entra en el backup; los modelos no.
- La **placa es la dueña de los huecos**. El móvil guarda una caché por placa (UUID del periférico) para mostrarlos sin conexión y restaurarlos en una placa nueva.
- Se pueden exportar e importar los datos en un archivo `.vozkey` (JSON sin secretos). iCloud vendrá después, con el mismo formato.
- Migración: en el primer arranque se copian las claves actuales al App Group. Las antiguas se conservan una versión y se borran en la siguiente.

## Consecuencias

- Hace falta un entitlement de App Group en la app y en la extensión, con su perfil de firma.
- Volver a una versión anterior después de la segunda versión pierde los datos migrados.
