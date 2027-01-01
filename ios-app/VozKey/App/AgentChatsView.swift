import SwiftUI

/// What a row of «Llamadas» opens: VozKey's chat, or an Agente's.
enum ChatRef: Hashable {
    case vozkey
    case agent(AgentChatRef)
}

/// «Llamadas»: VozKey's chat on top, then the chats of the Agentes («Conversaciones») and the live Agentes never
/// called («Sin llamar») while hc is on. On a wide screen the chosen chat is beside the list; on a narrow one it
/// pushes over it. «Contratar agente» makes an Agente, opens its chat and calls it there; swiping a row offers
/// «Borrar» (its messages) and «Despedir» (the Agente too).
struct AgentChatsView: View {
    @Environment(\.theme) private var theme
    /// nil while hc is off: only VozKey.
    let hc: HcPlugin?
    @Binding var path: [Screen]
    /// «Llamar» in VozKey's chat.
    let callVozKey: () -> Void
    var vozkey = AyudanteCall.shared
    /// The chat beside the list.
    @State private var selected: ChatRef?
    @State private var wide = false
    @State private var hiring = false
    /// The Agente «Despedir» asks about.
    @State private var firing: AgentChatList.Entry?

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
            .onChange(of: wide, initial: true) { _, wide in
                self.wide = wide
                follow(wide)
            }
        }
        .navigationTitle("Llamadas")
        .toolbar {
            if let hc, case .connected = hc.connection {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Contratar agente", systemImage: "person.badge.plus") { hiring = true }
                        .accessibilityIdentifier("hireButton")
                }
            }
        }
        // The Llamada covers the screen; hanging up leaves its chat open.
        .sheet(isPresented: $hiring) { if let hc { HcNewAgentSheet(plugin: hc) { open(.agent(.terminal($0))) } } }
        .firesAgent(hc, entry: $firing)
        .themedScreen()
    }

    private func list(wide: Bool) -> some View {
        let (conversations, uncalled) = hc?.chatList ?? ([], [])
        return List {
            Section { vozkeyRow(wide: wide) }.themedRow()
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

    private func vozkeyRow(wide: Bool) -> some View {
        let chat = vozkey.chat
        return link(.vozkey, wide: wide) {
            AgentChatRow(name: "VozKey", place: String(localized: "Ayudante · en este iPhone"), preview: chat.preview,
                         date: chat.lastActivity, hasNews: chat.hasNews)
        }
        .accessibilityIdentifier("chatRow-VozKey")
        .swipeActions {
            if !chat.messages.isEmpty {
                Button("Borrar", systemImage: "trash", role: .destructive) { chat.clear() }
            }
        }
    }

    private func rows(_ entries: [AgentChatList.Entry], wide: Bool) -> some View {
        ForEach(entries) { entry in
            link(.agent(entry.id), wide: wide, entry: entry) {
                AgentChatRow(name: entry.name, place: AgentChatList.place(machine: entry.machine, folder: entry.folder, core: hc?.core ?? ""),
                             task: entry.task, state: entry.stateWord, needsYou: entry.needsYou, preview: entry.preview,
                             date: entry.date, hasNews: entry.hasNews)
            }
            .accessibilityIdentifier("chatRow-\(entry.name)")
            .swipeActions {
                if let hc, let chat = entry.chat, !chat.messages.isEmpty {
                    Button("Borrar", systemImage: "trash", role: .destructive) {
                        if isSelected(.agent(entry.id), entry), entry.terminal == nil { selected = nil }
                        hc.forget(chat)
                    }
                }
                // Not the full swipe: it asks first.
                if hc != nil {
                    Button("Despedir", systemImage: "person.crop.circle.badge.xmark") { firing = entry }
                        .tint(theme.palette.warning)
                        .accessibilityIdentifier("fireButton")
                }
            }
        }
    }

    /// Beside the list a row chooses its chat; on a narrow screen it pushes it.
    @ViewBuilder private func link(_ ref: ChatRef, wide: Bool, entry: AgentChatList.Entry? = nil,
                                   @ViewBuilder label: () -> some View) -> some View {
        if wide {
            Button { selected = ref } label: { label() }
                .buttonStyle(.plain)
                .listRowBackground(isSelected(ref, entry) ? theme.palette.accent.opacity(0.18) : nil)
        } else {
            NavigationLink(value: Screen.chat(ref)) { label() }
        }
    }

    @ViewBuilder private var detail: some View {
        switch selected {
        case .vozkey:
            VozKeyChatView(call: vozkey, embedded: true, callNow: callVozKey)
                .scenePadding(.leading)
        case .agent(let ref) where hc?.entry(ref) != nil:
            if let hc {
                AgentChatView(hc: hc, ref: ref, embedded: true)
                    .id(ref)
                    // Beside the divider there is no system margin to take.
                    .scenePadding(.leading)
            }
        default:
            ContentUnavailableView("Elige una conversación", systemImage: "bubble.left.and.bubble.right")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The row of the chat beside the list: an Agente chosen in «Sin llamar» stays chosen once it has a chat.
    private func isSelected(_ ref: ChatRef, _ entry: AgentChatList.Entry?) -> Bool {
        guard let selected else { return false }
        if case .agent(.terminal(let address)) = selected, let entry { return entry.terminal?.address == address }
        return selected == ref
    }

    private func open(_ ref: ChatRef) {
        if wide { selected = ref } else { path.append(.chat(ref)) }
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

/// A row of «Llamadas»: the name, its task, where it runs, its state and last message, the time, and the dot of news.
private struct AgentChatRow: View {
    @Environment(\.theme) private var theme
    let name: String
    let place: String
    /// What the Agente works on, one line under its name (`AgentChatList.Entry.task`).
    var task: String?
    var state: String?
    var needsYou = false
    let preview: AgentChatMessage?
    let date: Date?
    let hasNews: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(theme.fonts.headline)
                    .lineLimit(1)
                if let task {
                    // Not a `Label`: in a list a label's icon takes a wide column of its own.
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "checklist").imageScale(.small)
                        Text(task).lineLimit(1)
                    }
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.text)
                }
                Text(place)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
                if let state {
                    Text(state)
                        .font(theme.fonts.caption)
                        .foregroundStyle(needsYou ? theme.palette.warning : theme.palette.secondaryText)
                }
                if let preview {
                    Text(preview.kind == .call ? String(localized: "Llamada") : preview.whole)
                        .font(theme.fonts.body)
                        .foregroundStyle(theme.palette.text)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                if let date {
                    // Once a minute: «ahora» becomes «1 min».
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text(AgentChatList.ago(date, now: context.date))
                            .font(theme.fonts.caption)
                            .foregroundStyle(theme.palette.secondaryText)
                    }
                }
                if needsYou || hasNews {
                    NewsDot(needsYou: needsYou)
                }
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(needsYou ? Text("Te necesita") : hasNews ? Text("Con novedades") : Text(""))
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
    /// nil while hc is off.
    let hc: HcPlugin?
    let vozkey: AyudanteChatStore
    let open: () -> Void

    var body: some View {
        let (conversations, uncalled) = hc?.chatList ?? ([], [])
        let needsYou = (conversations + uncalled).contains(where: \.needsYou)
        let news = vozkey.hasNews || conversations.contains(where: \.hasNews)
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
