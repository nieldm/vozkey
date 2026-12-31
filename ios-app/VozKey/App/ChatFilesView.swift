import PhotosUI
import SwiftUI

/// The clip beside a chat's field: photos from the library or files from Archivos, to go with the next message.
/// One past 8 MB or unreadable is left out and said in `problem`.
struct ChatAttachButton: View {
    @Binding var files: [ChatFile]
    @Binding var problem: LocalizedStringResource?
    @State private var photos: [PhotosPickerItem] = []
    @State private var choosingPhotos = false
    @State private var choosingFiles = false

    var body: some View {
        Menu {
            Button("Fotos", systemImage: "photo.on.rectangle") { choosingPhotos = true }
                .accessibilityIdentifier("chatAttachPhotos")
            Button("Archivo", systemImage: "doc") { choosingFiles = true }
                .accessibilityIdentifier("chatAttachFile")
        } label: {
            Label("Adjuntar", systemImage: "paperclip.circle.fill")
                .labelStyle(.iconOnly)
                .font(.title2)
        }
        .accessibilityIdentifier("chatAttach")
        .photosPicker(isPresented: $choosingPhotos, selection: $photos, maxSelectionCount: 5, matching: .images)
        .onChange(of: photos) { take(photos) }
        .fileImporter(isPresented: $choosingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            for url in (try? result.get()) ?? [] { add { () throws(ChatFile.Problem) in try ChatFile.file(at: url) } }
        }
    }

    /// The photos picked become JPEGs to send.
    private func take(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photos = []
        Task {
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    problem = "No se pudo leer la foto."
                    continue
                }
                add { () throws(ChatFile.Problem) in try ChatFile.photo(data) }
            }
        }
    }

    private func add(_ make: () throws(ChatFile.Problem) -> ChatFile) {
        do {
            files.append(try make())
            problem = nil
        } catch .tooBig {
            problem = "Pasa de 8 MB: no se puede enviar."
        } catch {
            problem = "No se pudo leer el archivo."
        }
    }
}

/// The files that go with the next message, above the field; each can be taken out.
struct ChatPickedFiles: View {
    @Environment(\.theme) private var theme
    @Binding var files: [ChatFile]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(files) { file in
                    HStack(spacing: 6) {
                        ChatAttachmentIcon(thumbnail: file.thumbnail)
                        Text(file.name)
                            .font(theme.fonts.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 140)
                        Button("Quitar", systemImage: "xmark.circle.fill") { files.removeAll { $0.id == file.id } }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(theme.palette.secondaryText)
                            .accessibilityIdentifier("chatRemoveFile")
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.palette.secondaryText.opacity(0.15)))
                }
            }
        }
        .accessibilityIdentifier("chatPickedFiles")
    }
}

/// A photo's thumbnail, or a document's symbol, beside its name.
struct ChatAttachmentIcon: View {
    @Environment(\.theme) private var theme
    let thumbnail: Data?
    var side: CGFloat = 28

    var body: some View {
        if let thumbnail, let image = UIImage(data: thumbnail) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            Image(systemName: "doc.fill")
                .foregroundStyle(theme.palette.secondaryText)
                .frame(width: side, height: side)
        }
    }
}
