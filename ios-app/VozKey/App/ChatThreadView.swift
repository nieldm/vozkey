import SwiftUI

/// A chat to read without calling, an Agente's or VozKey's: the whole conversation across Llamadas, a field to
/// write and «Llamar». Open, it stays seen: what arrives meanwhile is no news. The Llamada covers the main
/// screen as always (`CallView`); hanging up comes back here.
struct ChatThreadView<Cards: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    let subtitle: String
    /// What the Agente works on, in a strip above the conversation; nil shows none.
    var task: String?
    let lines: [CallLine]
    /// Shown while it has no lines.
    let empty: LocalizedStringResource
    /// Beside the list: the name goes in its own header, not in the navigation bar.
    var embedded = false
    var canWrite = true
    var callable = true
    /// «Retomando…» where «Llamar» goes.
    var resuming = false
    /// The clip beside the field: photos and files go with the message (an Agente's chat).
    var attaches = false
    let call: () -> Void
    /// «Despedir» in a menu beside «Llamar» (an Agente's chat).
    var fire: (() -> Void)?
    /// What is written, and the files picked; false gives them back with «No se pudo enviar».
    let send: (String, [ChatFile]) async -> Bool
    /// Opening it, and every message that arrives while it is open.
    let seen: () -> Void
    /// Above the field: the Ayudante's cards.
    @ViewBuilder let cards: () -> Cards

    @State private var draft = ""
    @State private var sending = false
    @State private var failed = false
    /// Picked, to go with the next message.
    @State private var files: [ChatFile] = []
    /// What went wrong with the last one picked: «Pasa de 8 MB».
    @State private var fileProblem: LocalizedStringResource?
    /// The answer open whole in a sheet.
    @State private var reading: CallLine?
    /// The task strip shows the task whole.
    @State private var showsTask = false
    @FocusState private var writing: Bool
    /// Below the last line: scrolling to it shows the end whole.
    private static var end: String { "chatEnd" }

    var body: some View {
        Group {
            if embedded {
                VStack(spacing: 0) { header; chatBody }
            } else {
                // Beside the list, the bar keeps «Llamadas».
                chatBody
                    .navigationTitle(title)
                    .navigationSubtitle(subtitle)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { callButton }
                        if fire != nil { ToolbarItem(placement: .topBarTrailing) { moreMenu } }
                    }
            }
        }
        .task(id: lines.last?.id) { seen() }
        .sheet(item: $reading) { line in
            NavigationStack {
                ScrollView {
                    Text(line.detail ?? line.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { reading = nil } }
                }
            }
        }
        .themedScreen()
    }

    /// The cards and the field sit in the conversation's bottom inset, so its scroll always ends above them and
    /// above the keyboard; tapping or dragging the conversation puts the keyboard away.
    private var chatBody: some View {
        conversation
            .safeAreaInset(edge: .top, spacing: 0) { taskStrip }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { writing = false })
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    cards()
                        .padding(.bottom, 8)
                        .readableColumn()
                    Divider()
                    composer
                }
                .background(.bar)
            }
    }

    /// The Agente's task, two lines at most; tapping it shows it whole.
    @ViewBuilder private var taskStrip: some View {
        if let task, !task.isEmpty {
            VStack(spacing: 0) {
                Button { showsTask.toggle() } label: {
                    Label(task, systemImage: "checklist")
                        .font(theme.fonts.caption)
                        .foregroundStyle(theme.palette.secondaryText)
                        .lineLimit(showsTask ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 8)
                .readableColumn()
                Divider()
            }
            .background(.bar)
            .accessibilityLabel(Text("Tarea: \(task)"))
            .accessibilityIdentifier("chatTask")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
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
            if fire != nil { moreMenu }
        }
        .padding(.vertical, 10)
        .readableColumn()
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Not lazy: with lines of different heights a lazy stack guesses the height and the last ones are cut.
                VStack(alignment: .leading, spacing: 10) {
                    if lines.isEmpty {
                        Text(empty)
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
                // Not `readableColumn()`: inside a scroll, the system margins it asks for replace the scroll's own
                // and the bottom inset is lost, so the last line ends under the field.
                .frame(maxWidth: ScreenLayout.readableWidth)
                .padding(.horizontal)
                .frame(maxWidth: .infinity)
                Color.clear.frame(height: 1).id(Self.end)
            }
            // Opens at the most recent message. Only for the first offset: anchored to the bottom on size changes too,
            // the scroll stops short of the end and the last line is cut.
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            // `onAppear` comes before the field below is measured: a scroll then stops above the end.
            .task {
                await Task.yield()
                proxy.scrollTo(Self.end, anchor: .bottom)
            }
            .onChange(of: lines.last?.id) { withAnimation { proxy.scrollTo(Self.end, anchor: .bottom) } }
            .onChange(of: writing) { if writing { withAnimation { proxy.scrollTo(Self.end, anchor: .bottom) } } }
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
            if let fileProblem {
                Text(fileProblem)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.warning)
                    .accessibilityIdentifier("chatFileProblem")
            }
            if !files.isEmpty { ChatPickedFiles(files: $files) }
            HStack(alignment: .bottom, spacing: 8) {
                if attaches {
                    ChatAttachButton(files: $files, problem: $fileProblem)
                        .disabled(sending || !canWrite)
                }
                TextField("Mensaje", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.roundedBorder)
                    .focused($writing)
                    .submitLabel(.send)
                    .onSubmit(submit)
                    .disabled(!canWrite)
                    .accessibilityIdentifier("chatInput")
                Button("Enviar", systemImage: "arrow.up.circle.fill", action: submit)
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .disabled(sending || !canWrite || (draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && files.isEmpty))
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
                writing = false
                call()
            }
            .disabled(!callable)
            .accessibilityIdentifier("chatCall")
        }
    }

    private var moreMenu: some View {
        Menu("Más", systemImage: "ellipsis.circle") {
            Button("Despedir", systemImage: "person.crop.circle.badge.xmark", role: .destructive) { fire?() }
                .accessibilityIdentifier("chatFire")
        }
        .accessibilityIdentifier("chatMore")
    }

    /// What is written goes out with the files picked; a failure gives them back.
    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let going = files
        guard !text.isEmpty || !going.isEmpty, !sending, canWrite else { return }
        draft = ""
        files = []
        failed = false
        fileProblem = nil
        sending = true
        Task {
            // On the phone the keyboard commits its suggestion after the tap and writes the text back.
            await Task.yield()
            clearIfSent(text)
            let sent = await send(text, going)
            if sent {
                clearIfSent(text)
            } else {
                draft = text
                files = going + files
                failed = true
            }
            sending = false
        }
    }

    /// The field still holds what was sent, or the keyboard put it back: it is emptied.
    private func clearIfSent(_ text: String) {
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = "" }
    }
}
