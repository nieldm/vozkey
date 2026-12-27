import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let vozkeyBackup = UTType(exportedAs: "com.nieldm.vozkey.backup", conformingTo: .json)
}

/// The `.vozkey` file as the system's file exporter sees it.
struct VozKeyBackupDocument: FileDocument {
    nonisolated static let readableContentTypes: [UTType] = [.vozkeyBackup]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration _: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Ajustes › Copia de seguridad: save the settings to a `.vozkey` file and load them back.
struct BackupSection: View {
    var storage: any SettingsStorage = UserDefaultsStorage.app
    @State private var document: VozKeyBackupDocument?
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        Section {
            Button("Exportar", systemImage: "square.and.arrow.up") {
                do {
                    document = try VozKeyBackupDocument(data: VozKeyBackup.export(storage))
                } catch {
                    message = String(localized: "No se pudo crear la copia.")
                }
            }
            .accessibilityIdentifier("backupExport")
            Button("Importar", systemImage: "square.and.arrow.down") { importing = true }
                .accessibilityIdentifier("backupImport")
        } header: {
            Text("Copia de seguridad")
        } footer: {
            Text("Guarda tus ajustes en un archivo .vozkey. Las claves no se incluyen.")
        }
        .fileExporter(isPresented: Binding { document != nil } set: { if !$0 { document = nil } },
                      document: document, contentType: .vozkeyBackup, defaultFilename: "VozKey") { result in
            if case .failure = result { message = String(localized: "No se pudo guardar el archivo.") }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.vozkeyBackup, .json]) { result in
            message = restore(result)
        }
        .alert(message ?? "", isPresented: Binding { message != nil } set: { if !$0 { message = nil } }) {
            Button("OK") {}
        }
    }

    private func restore(_ result: Result<URL, Error>) -> String {
        guard case let .success(url) = result else { return String(localized: "No se pudo abrir el archivo.") }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let count = try VozKeyBackup.restore(Data(contentsOf: url), into: storage)
            return String(localized: "Se importaron \(count) ajustes. Cierra y abre VozKey para verlos.")
        } catch VozKeyBackup.ReadError.newerVersion {
            return String(localized: "La copia es de una versión más nueva de VozKey.")
        } catch {
            return String(localized: "Este archivo no es una copia de VozKey.")
        }
    }
}
