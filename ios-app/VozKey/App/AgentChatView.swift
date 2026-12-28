import SwiftUI

/// The chat of one Agente, to read without calling: the whole conversation across Llamadas, a field to write
/// to it (its answers arrive here) and «Llamar». Open, it stays seen: what arrives meanwhile is no news.
/// The Llamada covers the main screen as always (`CallView`); hanging up comes back here.
struct AgentChatView: View {
    @Environment(\.theme) private var theme
    let hc: HcPlugin
    let ref: AgentChatRef
    /// Beside the list: the name goes in its own header, not in the navigation bar.
    var embedded = false
    @State private var draft = ""
    @State private var sending = false
    @State private var failed = false
    /// The answer open whole in a sheet.
    @State private var reading: CallLine?
    @FocusState private var writing: Bool

    private var entry: AgentChatList.Entry? { hc.entry(ref) }
    private var chat: AgentChat? { entry?.chat }
    private var lines: [CallLine] { chat?.messages.map(CallLine.init) ?? [] }
    private var resuming: Bool { chat.map(hc.isResuming) ?? false }
    /// «Llamar» works: its Agente is live, or it can be resumed (`HcPlugin.canCall`).
    private var callable: Bool { chat.map(hc.canCall) ?? (entry?.terminal != nil) }
    private var subtitle: String {
        guard let entry else { return "" }
        let place = AgentChatList.place(machine: entry.machine, folder: entry.folder, core: hc.core)
        return [place, entry.stateWord].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        Group {
            if embedded {
                VStack(spacing: 0) { header; chatBody }
            } else {
                // Beside the list, the bar keeps «Llamadas».
                chatBody
                    .navigationTitle(entry?.name ?? "")
                    .navigationSubtitle(subtitle)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { callButton } }
            }
        }
        // Opening it, and every message that arrives while it is open.
        .task(id: chat?.messages.last?.id) { if let chat { hc.chats.markSeen(chat.id) } }
        .sheet(item: $reading) { line in
            NavigationStack {
                ScrollView {
                    Text(line.detail ?? line.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(entry?.name ?? "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { reading = nil } }
                }
            }
        }
        .themedScreen()
    }

    private var chatBody: some View {
        VStack(spacing: 0) {
            conversation
            Divider()
            composer
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry?.name ?? "")
                    .font(theme.fonts.title)
                    .lineLimit(1)
                    .accessibilityIdentifier("chatTitle")
                Text(subtitle)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer()
            callButton
        }
        .padding(.vertical, 10)
        .readableColumn()
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if lines.isEmpty {
                        Text(entry?.terminal == nil ? "Este Agente ya terminó." : "Escríbele o llámalo: lo que digáis queda aquí.")
                            .font(theme.fonts.caption)
                            .foregroundStyle(theme.palette.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                    }
                    ForEach(lines) { line in
                        // «Más detalle» reads aloud, which is for a Llamada: here «Ver más» opens it whole.
                        CallLineView(line: line, last: false, plugin: nil) { reading = line }
                            .id(line.id)
                    }
                }
                .padding(.vertical)
                .readableColumn()
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: lines.last?.id) { _, id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityIdentifier("chatConversation")
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if failed {
                Text("No se pudo enviar")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.warning)
                    .accessibilityIdentifier("chatSendFailed")
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Mensaje", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.roundedBorder)
                    .focused($writing)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .disabled(entry?.terminal == nil)
                    .accessibilityIdentifier("chatInput")
                Button("Enviar", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .disabled(sending || entry?.terminal == nil || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("chatSend")
            }
        }
        .padding(.vertical, 10)
        .readableColumn()
    }

    @ViewBuilder private var callButton: some View {
        if resuming {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Retomando…").font(theme.fonts.caption)
            }
            .accessibilityIdentifier("chatResuming")
        } else {
            Button("Llamar", systemImage: "phone.fill") {
                Task {
                    guard let entry, let chat = hc.chatForUse(entry) else { return }
                    writing = false
                    await hc.call(chat)
                }
            }
            .disabled(!callable)
            .accessibilityIdentifier("chatCall")
        }
    }

    /// What is written goes to the Agente and into its chat; a failure gives the text back.
    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending, let entry, let chat = hc.chatForUse(entry) else { return }
        draft = ""
        failed = false
        sending = true
        Task {
            if !(await hc.send(text, to: chat)) {
                draft = text
                failed = true
            }
            sending = false
        }
    }
}
