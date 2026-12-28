import SwiftUI

/// «Llamadas»: the chats of the Agentes («Conversaciones») and the live Agentes never called («Sin llamar»).
/// On a wide screen the chosen chat is beside the list; on a narrow one it pushes over it.
struct AgentChatsView: View {
    @Environment(\.theme) private var theme
    let hc: HcPlugin
    @Binding var path: [Screen]
    /// The chat beside the list.
    @State private var selected: AgentChatRef?

    var body: some View {
        GeometryReader { geo in
            let wide = ScreenLayout.splitsChats(width: geo.size.width)
            HStack(spacing: 0) {
                list(wide: wide)
                    .frame(width: wide ? ScreenLayout.chatListWidth(in: geo.size.width) : nil)
                if wide {
                    Divider().ignoresSafeArea()
                    detail
                }
            }
            .onChange(of: wide, initial: true) { _, wide in follow(wide) }
        }
        .navigationTitle("Llamadas")
        .themedScreen()
    }

    @ViewBuilder private func list(wide: Bool) -> some View {
        let (conversations, uncalled) = hc.chatList
        if conversations.isEmpty, uncalled.isEmpty {
            ContentUnavailableView("Sin Agentes", systemImage: "bubble.left.and.bubble.right",
                                   description: Text("Aquí aparecen los Agentes de hc y lo que habláis, en una Llamada o por escrito."))
                .accessibilityIdentifier("chatsEmpty")
        } else {
            List {
                if !conversations.isEmpty {
                    Section("Conversaciones") { rows(conversations, wide: wide) }.themedRow()
                }
                if !uncalled.isEmpty {
                    Section("Sin llamar") { rows(uncalled, wide: wide) }.themedRow()
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(theme.id == .system ? .automatic : .hidden)
        }
    }

    private func rows(_ entries: [AgentChatList.Entry], wide: Bool) -> some View {
        ForEach(entries) { entry in
            Group {
                if wide {
                    Button { selected = entry.id } label: { AgentChatRow(entry: entry, core: hc.core) }
                        .buttonStyle(.plain)
                        .listRowBackground(isSelected(entry) ? theme.palette.accent.opacity(0.18) : nil)
                } else {
                    NavigationLink(value: Screen.chat(entry.id)) { AgentChatRow(entry: entry, core: hc.core) }
                }
            }
            .accessibilityIdentifier("chatRow-\(entry.name)")
            .swipeActions {
                if let chat = entry.chat, !chat.messages.isEmpty {
                    Button("Borrar", systemImage: "trash", role: .destructive) {
                        if isSelected(entry), entry.terminal == nil { selected = nil }
                        hc.forget(chat)
                    }
                }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let selected, hc.entry(selected) != nil {
            AgentChatView(hc: hc, ref: selected, embedded: true)
                .id(selected)
                // Beside the divider there is no system margin to take.
                .scenePadding(.leading)
        } else {
            ContentUnavailableView("Elige un Agente", systemImage: "bubble.left.and.bubble.right")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The row of the chat beside the list: an Agente chosen in «Sin llamar» stays chosen once it has a chat.
    private func isSelected(_ entry: AgentChatList.Entry) -> Bool {
        guard let selected else { return false }
        if case .terminal(let address) = selected { return entry.terminal?.address == address }
        return selected == entry.id
    }

    /// Folding or resizing keeps the chat open: beside the list when it widens, pushed when it narrows.
    private func follow(_ wide: Bool) {
        if wide, case .chat(let ref) = path.last {
            selected = ref
            path.removeLast()
        } else if !wide, let ref = selected {
            selected = nil
            path.append(.chat(ref))
        }
    }
}

/// A row of «Llamadas»: the name, where it runs, its state and last message, the time, and the dot of news.
private struct AgentChatRow: View {
    @Environment(\.theme) private var theme
    let entry: AgentChatList.Entry
    let core: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(theme.fonts.headline)
                    .lineLimit(1)
                Text(AgentChatList.place(machine: entry.machine, folder: entry.folder, core: core))
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
                if let state = entry.stateWord {
                    Text(state)
                        .font(theme.fonts.caption)
                        .foregroundStyle(entry.needsYou ? theme.palette.warning : theme.palette.secondaryText)
                }
                if let preview = entry.preview {
                    Text(preview.kind == .call ? String(localized: "Llamada") : preview.whole)
                        .font(theme.fonts.body)
                        .foregroundStyle(theme.palette.text)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                if let date = entry.date {
                    // Once a minute: «ahora» becomes «1 min».
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text(AgentChatList.ago(date, now: context.date))
                            .font(theme.fonts.caption)
                            .foregroundStyle(theme.palette.secondaryText)
                    }
                }
                if entry.needsYou || entry.hasNews {
                    NewsDot(needsYou: entry.needsYou)
                }
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(entry.needsYou ? Text("Te necesita") : entry.hasNews ? Text("Con novedades") : Text(""))
    }
}

/// The dot of news: the accent, orange when an Agente needs you.
struct NewsDot: View {
    @Environment(\.theme) private var theme
    let needsYou: Bool
    var size: CGFloat = 10

    var body: some View {
        Circle()
            .fill(needsYou ? theme.palette.warning : theme.palette.accent)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// «Llamadas» on the main screen's toolbar, with the dot when a chat has news or an Agente needs you.
struct ChatsButton: View {
    let hc: HcPlugin
    let open: () -> Void

    var body: some View {
        let (conversations, uncalled) = hc.chatList
        let needsYou = (conversations + uncalled).contains(where: \.needsYou)
        let news = conversations.contains(where: \.hasNews)
        Button(action: open) {
            Image(systemName: "bubble.left.and.bubble.right")
                .overlay(alignment: .topTrailing) {
                    if needsYou || news { NewsDot(needsYou: needsYou, size: 8).offset(x: 4, y: -3) }
                }
        }
        .accessibilityLabel(needsYou ? Text("Llamadas, un Agente te necesita") : news ? Text("Llamadas, con novedades") : Text("Llamadas"))
        .accessibilityIdentifier("chatsButton")
    }
}
