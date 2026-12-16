import ActivityKit
import SwiftUI
import WidgetKit

@main
struct VozKeyWidgets: WidgetBundle {
    var body: some Widget {
        DictationLiveActivity()
    }
}

struct DictationLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DictationActivityAttributes.self) { context in
            LockScreenView(attributes: context.attributes, state: context.state)
                .padding()
                .activityBackgroundTint(.black.opacity(0.6))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    TargetBadge(attributes: context.attributes, showName: true)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PhaseIcon(phase: context.state.phase)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(bodyText(context.state))
                        .font(.callout)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                TargetBadge(attributes: context.attributes, showName: false)
            } compactTrailing: {
                PhaseIcon(phase: context.state.phase)
            } minimal: {
                PhaseIcon(phase: context.state.phase)
            }
        }
    }
}

private func bodyText(_ s: DictationActivityAttributes.ContentState) -> String {
    switch s.phase {
    case .recording: s.transcript.isEmpty ? "Escuchando…" : s.transcript
    case .sending: "Enviando…"
    case .sent, .failed: s.message ?? (s.phase == .sent ? "Enviado" : "Error")
    }
}

private struct LockScreenView: View {
    let attributes: DictationActivityAttributes
    let state: DictationActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TargetBadge(attributes: attributes, showName: true)
                Spacer()
                PhaseIcon(phase: state.phase)
            }
            Text(bodyText(state))
                .font(.body)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct TargetBadge: View {
    let attributes: DictationActivityAttributes
    let showName: Bool

    var body: some View {
        HStack(spacing: 4) {
            if attributes.targetIcon.isEmpty {
                Image(systemName: attributes.targetSymbol)
            } else {
                Text(attributes.targetIcon)
            }
            if showName {
                Text(attributes.targetName).font(.headline).lineLimit(1)
            }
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
