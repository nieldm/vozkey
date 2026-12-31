import SwiftUI

/// One line of the Llamada: a bubble with the answer (cut at `CallView.previewLines`, «Ver más» opens it
/// whole) and its summary when it was read as one; or, where a Llamada started, its date as a separator.
struct CallLineView: View {
    @Environment(\.theme) private var theme
    let line: CallLine
    /// The last line: «Más detalle» goes under it.
    let last: Bool
    /// The plugin on the other side; nil in the Llamada with VozKey.
    let plugin: (any HoldsCalls)?
    let seeMore: () -> Void

    var body: some View {
        if let started = line.callStarted {
            Text("Llamada · \(started.formatted(.dateTime.day().month(.abbreviated).hour().minute()))")
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .accessibilityIdentifier("callSeparator")
        } else {
            bubble
        }
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            // A photo shows itself; a document, its name.
            ForEach(line.attachments, id: \.path) { attachment in
                Group {
                    if attachment.thumbnail != nil {
                        ChatAttachmentIcon(thumbnail: attachment.thumbnail, side: 120)
                            .accessibilityLabel(attachment.name)
                    } else {
                        Label {
                            Text(attachment.name).font(theme.fonts.caption).lineLimit(1).truncationMode(.middle)
                        } icon: {
                            ChatAttachmentIcon(thumbnail: nil)
                        }
                    }
                }
                .accessibilityIdentifier("callAttachment")
            }
            if !(line.detail ?? line.text).isEmpty {
                Text(line.detail ?? line.text)
                    .lineLimit(CallView.previewLines)
            }
            if CallView.isLong(line.detail ?? line.text) {
                Button("Ver más", systemImage: "arrow.up.left.and.arrow.down.right", action: seeMore)
                    .font(theme.fonts.caption)
                    .accessibilityIdentifier("callSeeMore")
            }
            if line.detail != nil {
                Label(line.text, systemImage: "text.badge.checkmark")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .accessibilityIdentifier("callSummary")
            }
            if line.detail != nil, last {
                Button("Más detalle", systemImage: "text.alignleft") {
                    Task { await plugin?.moreDetail() }
                }
                .font(theme.fonts.caption)
                .accessibilityIdentifier("callMoreDetail")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(line.fromUser ? Color.accentColor.opacity(0.2) : theme.palette.secondaryText.opacity(0.15)))
        .frame(maxWidth: .infinity, alignment: line.fromUser ? .trailing : .leading)
    }
}
