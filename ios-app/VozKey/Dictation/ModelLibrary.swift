import Foundation
import Observation

/// Which local models are on the phone. Each lives in its own folder under Application Support,
/// with a `ready` file naming its model folder, written only once the download finished.
@Observable
final class ModelLibrary {
    enum State: Equatable {
        case missing
        case downloading(Double)
        case ready
        case failed(String)
    }

    static let shared = ModelLibrary()

    private(set) var states: [SpeechModel: State] = [:]
    /// Bytes on disk of each downloaded model.
    private(set) var sizes: [SpeechModel: Int64] = [:]
    private let root: URL
    private var downloads: [SpeechModel: Task<Void, Never>] = [:]

    init(root: URL = .applicationSupportDirectory.appending(path: "Models")) {
        self.root = root
        for model in SpeechModel.allCases where model != .apple {
            states[model] = folder(for: model) == nil ? .missing : .ready
            if states[model] == .ready { sizes[model] = Self.size(of: base(for: model)) }
        }
    }

    func state(of model: SpeechModel) -> State { model == .apple ? .ready : states[model] ?? .missing }

    /// The folder to load a downloaded model from, or nil when it is not on the phone.
    /// It may not exist itself: Parakeet loads from its parent, where the download put the files.
    func folder(for model: SpeechModel) -> URL? {
        let base = base(for: model)
        guard let relative = try? String(contentsOf: base.appending(path: "ready"), encoding: .utf8) else { return nil }
        return base.appending(path: relative)
    }

    /// Records a finished download. `folder` is what the library returned, inside the model's base.
    func markReady(_ model: SpeechModel, folder: URL) throws {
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

    func download(_ model: SpeechModel) {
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
                let folder = try await LocalModels.download(model, into: base) { fraction in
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

    func cancel(_ model: SpeechModel) {
        downloads[model]?.cancel()
    }

    func delete(_ model: SpeechModel) async {
        cancel(model)
        await LocalModels.shared.unload(model)
        try? FileManager.default.removeItem(at: base(for: model))
        states[model] = .missing
        sizes[model] = nil
    }

    private func base(for model: SpeechModel) -> URL { root.appending(path: model.rawValue) }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String { hasSuffix(suffix) ? String(dropLast(suffix.count)) : self }
}
