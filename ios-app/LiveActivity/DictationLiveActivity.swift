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
                    HStack(spacing: 8) {
                        RunningTime(state: context.state, stopped: context.isStale)
                        StatusIcon(state: context.state, stopped: context.isStale)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(bodyText(context.state, stopped: context.isStale))
                            .font(.callout)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        LastCommand(state: context.state)
                    }
                }
            } compactLeading: {
                TargetBadge(target: context.state.target, showName: false)
            } compactTrailing: {
                if let c = context.state.command, !context.isStale {
                    CommandName(command: c).font(.caption).frame(maxWidth: 90)
                } else {
                    StatusIcon(state: context.state, stopped: context.isStale)
                }
            } minimal: {
                StatusIcon(state: context.state, stopped: context.isStale)
            }
        }
    }
}

/// `stopped`: the app no longer renews the activity, so it was ended while dictating.
private func bodyText(_ s: DictationActivityAttributes.ContentState, stopped: Bool) -> String {
    if stopped { return String(localized: "VozKey se ha detenido. Ábrela para seguir.") }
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
                RunningTime(state: state, stopped: stopped)
                StatusIcon(state: state, stopped: stopped)
            }
            Text(bodyText(state, stopped: stopped))
                .font(.body)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            LastCommand(state: state)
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
        } else if state.phase == .recording {
            VoiceBars(bars: state.bars)
        } else {
            PhaseIcon(phase: state.phase)
                .transition(.scale.combined(with: .opacity))
        }
    }
}

/// The voice as bars. The app sends them about once a second and the system animates between them.
private struct VoiceBars: View {
    let bars: [Int]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, step in
                Capsule().fill(.red).frame(width: 3, height: 4 + CGFloat(step) * 4)
            }
        }
        .frame(height: 20)
        .animation(.smooth(duration: 0.8), value: bars)
        .accessibilityLabel("Escuchando…")
    }
}

/// The time listening. The system keeps it running between updates.
private struct RunningTime: View {
    let state: DictationActivityAttributes.ContentState
    let stopped: Bool

    var body: some View {
        if state.phase == .recording, !stopped {
            Text(timerInterval: state.since...state.since.addingTimeInterval(8 * 3600), countsDown: false)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 52)
        }
    }
}

private struct CommandName: View {
    let command: DictationActivityAttributes.Command

    var body: some View {
        Label(command.label, systemImage: command.symbol)
            .lineLimit(1)
            .foregroundStyle(.tint)
    }
}

/// The last command run: bright while it is new, then dimmed.
private struct LastCommand: View {
    let state: DictationActivityAttributes.ContentState

    var body: some View {
        if let c = state.lastCommand {
            CommandName(command: c).font(.caption).opacity(state.command == nil ? 0.6 : 1)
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
