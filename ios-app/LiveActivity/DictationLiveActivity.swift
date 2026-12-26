import AppIntents
import ActivityKit
import SwiftUI
import WidgetKit

@main
struct VozKeyWidgets: WidgetBundle {
    var body: some Widget {
        DictationLiveActivity()
        DictateControl()
    }
}

/// El botón del Centro de control (y del botón de acción): abre VozKey grabando en el hueco activo.
struct DictateControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.nieldm.vozkey.dictate") {
            ControlWidgetButton(action: DictateIntent()) {
                Label("Dictar", systemImage: "mic.fill")
            }
        }
        .displayName("Dictar en VozKey")
        .description("Abre VozKey y empieza a grabar.")
    }
}

struct DictationLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DictationActivityAttributes.self) { context in
            LockScreenView(attributes: context.attributes, state: context.state, stopped: context.isStale)
                .padding()
                .activityBackgroundTint(.black.opacity(0.6))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    TargetBadge(target: context.state.target, showName: true)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StatusIcon(state: context.state, stopped: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(bodyText(context.state, stopped: context.isStale))
                        .font(.callout)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                TargetBadge(target: context.state.target, showName: false)
            } compactTrailing: {
                StatusIcon(state: context.state, stopped: context.isStale)
            } minimal: {
                StatusIcon(state: context.state, stopped: context.isStale)
            }
        }
    }
}

/// `stopped`: the app no longer renews the activity, so it was ended while dictating.
private func bodyText(_ s: DictationActivityAttributes.ContentState, stopped: Bool) -> String {
    if stopped { return String(localized: "VozKey se ha detenido. Ábrela para seguir.") }
    if let c = s.command { return c.label }
    return switch s.phase {
    case .recording: s.transcript.isEmpty ? String(localized: "Escuchando…") : s.transcript
    case .sending: String(localized: "Enviando…")
    case .sent, .failed: s.message ?? (s.phase == .sent ? String(localized: "Enviado") : String(localized: "Error"))
    }
}

private struct LockScreenView: View {
    let attributes: DictationActivityAttributes
    let state: DictationActivityAttributes.ContentState
    let stopped: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TargetBadge(target: state.target, showName: true)
                Spacer()
                StatusIcon(state: state, stopped: stopped)
            }
            Text(bodyText(state, stopped: stopped))
                .font(.body)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct TargetBadge: View {
    let target: DictationActivityAttributes.Target
    let showName: Bool

    var body: some View {
        HStack(spacing: 4) {
            if target.icon.isEmpty {
                Image(systemName: target.symbol)
            } else {
                Text(target.icon)
            }
            if showName {
                Text(target.name).font(.headline).lineLimit(1)
            }
        }
        .id(target)
        .transition(.push(from: .bottom))
    }
}

/// The command just run replaces the phase icon for a moment, with a bounce.
private struct StatusIcon: View {
    let state: DictationActivityAttributes.ContentState
    let stopped: Bool

    var body: some View {
        if stopped {
            Image(systemName: "mic.slash.fill").foregroundStyle(.secondary)
        } else if let c = state.command {
            Image(systemName: c.symbol)
                .foregroundStyle(.tint)
                .symbolEffect(.bounce, value: c)
                .transition(.scale.combined(with: .opacity))
        } else {
            PhaseIcon(phase: state.phase)
                .transition(.scale.combined(with: .opacity))
        }
    }
}

private struct PhaseIcon: View {
    let phase: DictationActivityAttributes.ContentState.Phase

    var body: some View {
        switch phase {
        case .recording: Image(systemName: "mic.fill").foregroundStyle(.red)
        case .sending: Image(systemName: "arrow.up.circle").foregroundStyle(.blue)
        case .sent: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}
