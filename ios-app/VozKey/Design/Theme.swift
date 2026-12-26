import SwiftUI
import UIKit

/// Design tokens. Views read colors, fonts and shapes from here, never literals,
/// so a new look is one more `Theme` value.
struct Theme: Equatable {
    enum ID: String, CaseIterable, Identifiable, Codable {
        case system, retro
        var id: String { rawValue }
        var name: String {
            switch self {
            case .system: String(localized: "Sistema")
            case .retro: String(localized: "Retro")
            }
        }
        var theme: Theme {
            switch self {
            case .system: .system
            case .retro: .retro
            }
        }
    }

    struct Palette: Equatable {
        var background: Color
        var surface: Color
        var text: Color
        var secondaryText: Color
        var tertiaryText: Color
        var accent: Color
        var onAccent: Color
        var recording: Color
        var success: Color
        var warning: Color
        var border: Color
    }

    struct Fonts: Equatable {
        var title: Font
        var headline: Font
        var body: Font
        var transcript: Font
        var caption: Font
        var label: Font
    }

    var id: ID
    var palette: Palette
    var fonts: Fonts
    var radius: CGFloat
    var borderWidth: CGFloat
    var spacing: CGFloat
    /// The system's light and dark modes apply; a fixed look forces its own scheme.
    var colorScheme: ColorScheme?
    /// Sprites drawn instead of SF Symbols (asset names), if the theme has them.
    var micIdle: String?
    var micListening: String?
}

extension Theme {
    static let system = Theme(
        id: .system,
        palette: Palette(
            background: Color(.systemBackground),
            surface: Color(.secondarySystemBackground),
            text: .primary,
            secondaryText: .secondary,
            tertiaryText: Color(.tertiaryLabel),
            accent: .accentColor,
            onAccent: .white,
            recording: .red,
            success: .green,
            warning: .orange,
            border: .clear
        ),
        fonts: Fonts(
            title: .title.bold(),
            headline: .headline,
            body: .body,
            transcript: .title2,
            caption: .caption,
            label: .subheadline.weight(.medium)
        ),
        radius: 18,
        borderWidth: 0,
        spacing: 16,
        colorScheme: nil
    )

    /// Four-green handheld LCD, pixel font, square corners and 1 px borders.
    static let retro: Theme = {
        let darkest = Color(red: 0x0F / 255, green: 0x38 / 255, blue: 0x0F / 255)
        let dark = Color(red: 0x30 / 255, green: 0x62 / 255, blue: 0x30 / 255)
        let light = Color(red: 0x8B / 255, green: 0xAC / 255, blue: 0x0F / 255)
        let lightest = Color(red: 0x9B / 255, green: 0xBC / 255, blue: 0x0F / 255)
        return Theme(
            id: .retro,
            palette: Palette(
                background: darkest,
                surface: dark,
                text: lightest,
                secondaryText: light,
                tertiaryText: light.opacity(0.7),
                accent: lightest,
                onAccent: darkest,
                recording: light,
                success: lightest,
                warning: lightest,
                border: light
            ),
            fonts: Fonts(
                title: pixelFont(34, .title),
                headline: pixelFont(24, .headline),
                body: pixelFont(22, .body),
                transcript: pixelFont(30, .title2),
                caption: pixelFont(18, .caption),
                label: pixelFont(20, .subheadline)
            ),
            radius: 0,
            borderWidth: 2,
            spacing: 16,
            colorScheme: .dark,
            micIdle: "RetroMic",
            micListening: "RetroMicOn"
        )
    }()
}

/// VT323 if bundled, else the system monospaced font; scales with Dynamic Type.
private func pixelFont(_ size: CGFloat, _ style: Font.TextStyle) -> Font {
    UIFont(name: "VT323-Regular", size: size) != nil
        ? .custom("VT323-Regular", size: size, relativeTo: style)
        : .system(style, design: .monospaced).bold()
}

extension EnvironmentValues {
    @Entry var theme: Theme = .system
}

/// The theme the person chose in Settings.
@Observable
final class ThemeChoice {
    static let shared = ThemeChoice()
    private static let key = StorageKey("theme", default: Theme.ID.system)
    private let storage: any SettingsStorage

    var id: Theme.ID {
        didSet { storage[Self.key] = id }
    }

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        id = storage[Self.key]
    }
}

/// Applies the chosen theme at the app root: environment, tint, scheme and list backgrounds.
struct Themed: ViewModifier {
    private let choice = ThemeChoice.shared

    func body(content: Content) -> some View {
        let theme = choice.id.theme
        // No branching here: a different view type would rebuild the app and drop navigation.
        content
            .environment(\.theme, theme)
            .preferredColorScheme(theme.colorScheme)
            .tint(theme.id == .system ? nil : theme.palette.accent)
    }
}

/// Screen background and grouped-list styling for one screen.
struct ThemedScreen: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if theme.id == .system {
            content
        } else {
            content
                .font(theme.fonts.body)
                .foregroundStyle(theme.palette.text)
                .scrollContentBackground(.hidden)
                .background(theme.palette.background.ignoresSafeArea())
                .toolbarBackground(theme.palette.background, for: .navigationBar)
                .listRowBackground(theme.palette.surface)
        }
    }
}

extension View {
    /// Between the system's side margins, which on an iPhone Duo differ on each side, and no wider than `width`.
    func readableColumn(width: CGFloat = ScreenLayout.readableWidth) -> some View {
        frame(maxWidth: width)
            .modifier(SystemMargins())
            .frame(maxWidth: .infinity)
    }

    /// The system's side margins.
    func systemMargins() -> some View { modifier(SystemMargins()) }

    func themedScreen() -> some View { modifier(ThemedScreen()) }

    /// Row background for themed lists (no-op on the system theme).
    func themedRow() -> some View { modifier(ThemedRow()) }
}

/// Beside the iPhone Duo's vertical bar the margin is 0: the safe area already leaves the space.
private struct SystemMargins: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.contentMargins(for: .container, edges: .horizontal)
        } else {
            content.padding(.horizontal)
        }
    }
}

private struct ThemedRow: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if theme.id == .system {
            content
        } else {
            content.listRowBackground(theme.palette.surface)
        }
    }
}

// MARK: - Components

/// A surface block: card, editor background.
struct VKCard<Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(theme.palette.surface))
            .overlay(shape.stroke(theme.palette.border, lineWidth: theme.borderWidth))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: theme.radius) }
}

/// Small capsule with an icon and a word.
struct VKBadge: View {
    @Environment(\.theme) private var theme
    let text: String
    let symbol: String
    var tint: Color?

    var body: some View {
        let color = tint ?? theme.palette.secondaryText
        Label(text, systemImage: symbol)
            .font(theme.fonts.caption)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(color)
            .background(RoundedRectangle(cornerRadius: theme.radius == 0 ? 0 : 99).fill(color.opacity(0.15)))
    }
}

/// The big dictation button.
struct VKMicButton: View {
    @Environment(\.theme) private var theme
    let listening: Bool
    var preparing = false
    /// A model is working on the text: the button takes the warning color and its icon pulses.
    var processing = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            mic
                .opacity(preparing ? 0.4 : 1)
                .overlay { if preparing { ProgressView().controlSize(.large).tint(theme.palette.text) } }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var mic: some View {
            if let sprite = listening ? theme.micListening : theme.micIdle {
                Image(sprite)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: 112, height: 112)
            } else {
                Image(systemName: listening ? "stop.fill" : processing ? "sparkles" : "mic.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(theme.palette.onAccent)
                    .symbolEffect(.breathe, isActive: processing)
                    .frame(width: 96, height: 96)
                    .background(Circle().fill(processing ? theme.palette.warning
                                              : listening ? theme.palette.recording : theme.palette.accent))
                    .animation(.easeInOut(duration: 0.3), value: processing)
            }
    }
}

/// Bars that follow the mic level while listening, newest on the right. Levels go from 0 to 1.
struct VKWaveform: View {
    @Environment(\.theme) private var theme
    let levels: [Float]
    var bars = 40

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<bars, id: \.self) { i in
                let index = levels.count - bars + i
                let level = index >= 0 ? CGFloat(levels[index]) : 0
                Capsule()
                    .fill(theme.palette.recording)
                    .frame(maxWidth: .infinity)
                    .frame(height: 4 + level * 36)
            }
        }
        .frame(height: 40)
        .animation(.linear(duration: 0.1), value: levels)
        .accessibilityHidden(true)
    }
}

/// Round secondary button next to the mic (cancel).
struct VKRoundButton: View {
    @Environment(\.theme) private var theme
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(theme.palette.text)
                .frame(width: 52, height: 52)
                .background(Circle().fill(theme.palette.surface))
                .overlay(Circle().stroke(theme.palette.border, lineWidth: theme.borderWidth))
        }
        .buttonStyle(.plain)
    }
}
