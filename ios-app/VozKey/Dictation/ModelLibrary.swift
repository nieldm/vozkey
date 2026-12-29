import Foundation
import Observation

/// A model that can live on the phone: speech models, the models that polish text and Kitten's voice.
nonisolated protocol DownloadableModel: RawRepresentable<String>, CaseIterable, Hashable, Identifiable, Sendable
    where AllCases == [Self] {
    var name: String { get }
    var detail: String { get }
    /// Comes with the system: nothing to download or delete.
    var builtIn: Bool { get }
    /// Downloads into `base` and returns the folder the model loads from.
    static func download(_ model: Self, into base: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    /// Frees its memory if it is loaded.
    static func unload(_ model: Self) async
}

/// The libraries share one folder: their raw values never collide.
enum Libraries {
    static let speech = ModelLibrary<SpeechModel>()
    static let polish = ModelLibrary<PolishModel>()
    static let kitten = ModelLibrary<KittenVoiceModel>()
}

extension ModelLibrary where Model == SpeechModel {
    static var shared: ModelLibrary<SpeechModel> { Libraries.speech }
}

enum ModelState: Equatable {
    case missing
    case downloading(Double)
    case ready
    case failed(String)
}

/// Which local models are on the phone. Each lives in its own folder under Application Support,
/// with a `ready` file naming its model folder, written only once the download finished.
@Observable
final class ModelLibrary<Model: DownloadableModel> {
    typealias State = ModelState

    private(set) var states: [Model: State] = [:]
    /// Bytes on disk of each downloaded model.
    private(set) var sizes: [Model: Int64] = [:]
    private let root: URL
    private var downloads: [Model: Task<Void, Never>] = [:]

    init(root: URL = .applicationSupportDirectory.appending(path: "Models")) {
        self.root = root
        for model in Model.allCases where !model.builtIn {
            states[model] = folder(for: model) == nil ? .missing : .ready
            if states[model] == .ready { sizes[model] = Self.size(of: base(for: model)) }
        }
    }

    func state(of model: Model) -> State { model.builtIn ? .ready : states[model] ?? .missing }

    /// The folder to load a downloaded model from, or nil when it is not on the phone.
    /// It may not exist itself: Parakeet loads from its parent, where the download put the files.
    func folder(for model: Model) -> URL? {
        let base = base(for: model)
        guard let relative = try? String(contentsOf: base.appending(path: "ready"), encoding: .utf8) else { return nil }
        return base.appending(path: relative)
    }

    /// Records a finished download. `folder` is what the library returned, inside the model's base.
    func markReady(_ model: Model, folder: URL) throws {
        let basePath = Self.plainPath(base(for: model))
        let path = Self.plainPath(folder)
        guard path.hasPrefix(basePath + "/") else { throw CocoaError(.fileNoSuchFile) }
        try String(path.dropFirst(basePath.count + 1)).write(to: base(for: model).appending(path: "ready"), atomically: true, encoding: .utf8)
        states[model] = .ready
        sizes[model] = Self.size(of: base(for: model))
    }

    private static func size(of folder: URL) -> Int64 {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        return (files?.allObjects as? [URL] ?? []).reduce(0) {
            $0 + Int64((try? $1.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
    }

    private static func plainPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false).trimmingSuffix("/")
    }

    func download(_ model: Model) {
        guard state(of: model) != .ready, downloads[model] == nil else { return }
        states[model] = .downloading(0)
        let base = base(for: model)
        downloads[model] = Task {
            do {
                try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                // Hundreds of MB that download again on demand: keep them out of iCloud backups.
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                var root = root
                try root.setResourceValues(values)
                let folder = try await Model.download(model, into: base) { fraction in
                    Task { @MainActor in
                        if case .downloading = self.states[model] { self.states[model] = .downloading(fraction) }
                    }
                }
                try markReady(model, folder: folder)
            } catch is CancellationError {
                states[model] = .missing
            } catch {
                states[model] = .failed(error.localizedDescription)
            }
            downloads[model] = nil
        }
    }

    func cancel(_ model: Model) {
        downloads[model]?.cancel()
    }

    func delete(_ model: Model) async {
        cancel(model)
        await Model.unload(model)
        try? FileManager.default.removeItem(at: base(for: model))
        states[model] = .missing
        sizes[model] = nil
    }

    private func base(for model: Model) -> URL { root.appending(path: model.rawValue) }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String { hasSuffix(suffix) ? String(dropLast(suffix.count)) : self }
}
