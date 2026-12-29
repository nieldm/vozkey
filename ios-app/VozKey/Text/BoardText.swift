import Foundation

// The interface words for the Board types. Board exposes cases and ids (ADR 0002); the text
// the person sees lives here, in Features, so the board layer knows no language.

extension VozKeyProtocol.Target {
    /// The name, falling back to "Hueco N" (or "USB") when unnamed.
    var title: String { name.isEmpty ? Self.title(id) : name }

    /// "icon name", falling back to "Hueco N" (or "USB") when unnamed.
    var label: String { icon.isEmpty ? title : "\(icon) \(title)" }

    /// "Hueco N", "USB", "Mac por la red" or "Todos" for an id with no record.
    static func title(_ id: UInt8) -> String {
        switch id {
        case VozKeyProtocol.broadcastTarget: String(localized: "Todos")
        case VozKeyProtocol.usbTarget: "USB"
        case VozKeyProtocol.networkMacTarget: String(localized: "Mac por la red")
        default: String(localized: "Hueco \(id + 1)")
        }
    }
}

extension BoardLinkError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .notConnected: String(localized: "Sin placa: esto necesita la placa VozKey")
        case .busy: String(localized: "Ya se está enviando un mensaje")
        case .typingTimeout: String(localized: "La placa no terminó de escribir")
        case .noService: String(localized: "La placa no expone el servicio VozKey")
        case .noCommand: String(localized: "Falta la característica command")
        case .invalidResponse: String(localized: "Respuesta no válida de la placa")
        case .system(let description): description
        }
    }
}

extension NetworkMacError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .wrongCode: String(localized: "El código no es el que muestra el Mac")
        case .noAnswer: String(localized: "El Mac no contestó. Comprueba que muestra el código y está en la misma wifi.")
        }
    }
}

extension HostAction.Kind {
    var name: String {
        switch self {
        case .openApp: String(localized: "Abrir app")
        case .runShortcut: String(localized: "Ejecutar atajo o comando")
        case .volumeUp: String(localized: "Subir volumen")
        case .volumeDown: String(localized: "Bajar volumen")
        case .mute: String(localized: "Silenciar")
        case .setVolume: String(localized: "Fijar volumen")
        case .audioOutput: String(localized: "Salida de audio")
        case .playPause: String(localized: "Play / pausa")
        case .next: String(localized: "Siguiente")
        case .previous: String(localized: "Anterior")
        case .openURL: String(localized: "Abrir enlace")
        case .activateApp: String(localized: "Cambiar a app")
        case .focusWindow: String(localized: "Cambiar a ventana")
        case .refresh: String(localized: "Actualizar apps")
        }
    }

    /// What the argument means, or nil when the action takes none.
    var argument: (label: String, example: String)? {
        switch self {
        case .openApp: (String(localized: "App"), "Safari")
        case .runShortcut: (String(localized: "Atajo (Mac) o comando (Deck)"), String(localized: "Modo concentración"))
        case .setVolume: (String(localized: "Volumen 0–100"), "30")
        case .audioOutput: (String(localized: "Dispositivo"), "AirPods")
        case .openURL: (String(localized: "Enlace"), "steam://rungameid/570")
        case .activateApp: (String(localized: "Identificador de la app"), "com.apple.Safari")
        default: nil
        }
    }
}

extension MandoButton {
    var name: String {
        switch self {
        case .a: "A"
        case .b: "B"
        case .x: "X"
        case .y: "Y"
        case .lb: "LB"
        case .rb: "RB"
        case .lt: "LT"
        case .rt: "RT"
        case .back: "Back"
        case .start: "Start"
        case .leftStick: String(localized: "Clic stick izquierdo")
        case .rightStick: String(localized: "Clic stick derecho")
        case .guide: "Guide"
        case .up: String(localized: "Cruceta arriba")
        case .down: String(localized: "Cruceta abajo")
        case .left: String(localized: "Cruceta izquierda")
        case .right: String(localized: "Cruceta derecha")
        }
    }
}

extension KeyCombo {
    /// `symbols`, with the key named in the interface language.
    var display: String {
        guard key == Self.space else { return symbols }
        return String(symbols.dropLast(HIDKey.space.label.count)) + HIDKey.space.title
    }

    private static let space = HIDKey.space.code
}

extension HIDKey {
    static let space = all.first { $0.code == 0x2C }!

    /// The label the picker shows: the space bar is the one key with a word for a name.
    var title: String { code == Self.space.code ? String(localized: "Espacio") : label }
}

extension HIDKey.Group {
    var name: String {
        switch self {
        case .editing: String(localized: "Edición")
        case .navigation: String(localized: "Navegación")
        case .letters: String(localized: "Letras")
        case .numbers: String(localized: "Números")
        case .symbols: String(localized: "Signos")
        case .function: String(localized: "Función")
        }
    }
}
