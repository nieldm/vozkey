import SwiftUI

/// The chat of one Agente (`ChatThreadView`): what is written goes to it (`terminal.send`), with the photos and files
/// picked beside its terminal (`terminal.put`), and its answers arrive here; «Llamar» calls it, or resumes it when it
/// finished.
struct AgentChatView: View {
    let hc: HcPlugin
    let ref: AgentChatRef
    var embedded = false

    private var entry: AgentChatList.Entry? { hc.entry(ref) }
    private var chat: AgentChat? { entry?.chat }
    private var subtitle: String {
        guard let entry else { return "" }
        let place = AgentChatList.place(machine: entry.machine, folder: entry.folder, core: hc.core)
        return [place, entry.stateWord].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        ChatThreadView(title: entry?.name ?? "", subtitle: subtitle, lines: chat?.messages.map(CallLine.init) ?? [],
                       empty: entry?.terminal == nil ? "Este Agente ya terminó." : "Escríbele o llámalo: lo que digáis queda aquí.",
                       embedded: embedded, canWrite: entry?.terminal != nil,
                       // «Llamar» works: its Agente is live, or it can be resumed (`HcPlugin.canCall`).
                       callable: chat.map(hc.canCall) ?? (entry?.terminal != nil),
                       resuming: chat.map(hc.isResuming) ?? false,
                       attaches: true,
                       call: {
                           Task {
                               guard let entry, let chat = hc.chatForUse(entry) else { return }
                               await hc.call(chat)
                           }
                       },
                       send: { text, files in
                           guard let entry, let chat = hc.chatForUse(entry) else { return false }
                           return await hc.send(text, files: files, to: chat)
                       },
                       seen: { if let chat { hc.chats.markSeen(chat.id) } },
                       cards: { EmptyView() })
    }
}

/// VozKey's chat (`ChatThreadView`): what is written goes to the Ayudante, which answers here without a word aloud
/// and does what is asked with its Herramientas; its Ejecutar / Cancelar card and its steps show above the field.
/// «Llamar» opens the Llamada with VozKey, which continues this chat.
struct VozKeyChatView: View {
    @Environment(\.theme) private var theme
    let call: AyudanteCall
    var embedded = false
    let callNow: () -> Void

    private var ayudante: Ayudante { call.ayudante }

    var body: some View {
        ChatThreadView(title: "VozKey", subtitle: String(localized: "Ayudante · en este iPhone"), lines: call.chat.messages.map(CallLine.init),
                       empty: "Pregúntale o llámalo: lo que habléis queda aquí.", embedded: embedded,
                       call: callNow, send: { text, _ in await call.write(text) }, seen: call.chat.markSeen, cards: {
            if ayudante.running {
                AyudanteRunCard(ayudante: ayudante)
            } else if let proposal = ayudante.pending, proposal.command != nil {
                AyudanteCard(proposal: proposal, steps: ayudante.steps, run: call.runProposal) { ayudante.cancel() }
            } else if call.thinking {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("VozKey está pensando…").font(theme.fonts.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("chatThinking")
            }
        })
        // An answer read here leaves no card on the main screen.
        .onDisappear { if !ayudante.running, call.call == nil { ayudante.cancel() } }
    }
}
