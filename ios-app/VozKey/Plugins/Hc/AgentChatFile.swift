import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A photo or a file to send to an Agente, picked in its chat and not yet sent. It goes beside its terminal with
/// `terminal.put`, and its path goes in the message, so the Agente reads it there.
struct ChatFile: Identifiable, Hashable, Sendable {
    /// What `terminal.put` takes at most.
    static let maxBytes = 8 * 1024 * 1024
    /// A photo's longest side once sent: enough for an Agente to read it, far under `maxBytes`.
    static let photoSide = 2048
    static let thumbnailSide = 160

    enum Problem: Error, Equatable {
        /// Past `maxBytes`.
        case tooBig
        /// Not an image it can read, or a file it cannot open.
        case unreadable
    }

    var id = UUID()
    /// Its name beside the terminal, with no spaces so its path pastes as one word: «foto-1031-1015.jpg».
    var name: String
    var data: Data
    /// A small JPEG for the chat, when it is an image.
    var thumbnail: Data?

    var isImage: Bool { thumbnail != nil }

    /// A file picked in Archivos, as it is; an image gets its thumbnail.
    static func file(named name: String, data: Data) throws(Problem) -> ChatFile {
        guard data.count <= maxBytes else { throw .tooBig }
        let isImage = UTType(filenameExtension: (name as NSString).pathExtension)?.conforms(to: .image) ?? false
        return ChatFile(name: safeName(name), data: data, thumbnail: isImage ? thumbnail(of: data) : nil)
    }

    /// The file at `url`, from Archivos (security scoped).
    static func file(at url: URL) throws(Problem) -> ChatFile {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxBytes else { throw .tooBig }
        guard let data = try? Data(contentsOf: url) else { throw .unreadable }
        return try file(named: url.lastPathComponent, data: data)
    }

    /// A photo from the library, HEIC or not, as a JPEG at most `photoSide` on its longest side.
    static func photo(_ data: Data, date: Date = Date()) throws(Problem) -> ChatFile {
        guard let jpeg = jpeg(of: data, side: photoSide, quality: 0.8) else { throw .unreadable }
        guard jpeg.count <= maxBytes else { throw .tooBig }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "MMdd-HHmmss"
        return ChatFile(name: "foto-\(stamp.string(from: date)).jpg", data: jpeg, thumbnail: thumbnail(of: data))
    }

    static func thumbnail(of data: Data) -> Data? { jpeg(of: data, side: thumbnailSide, quality: 0.7) }

    /// Spaces and slashes become «-»: hc keeps the name, and the path goes in the message as one word.
    static func safeName(_ name: String) -> String {
        let cleaned = name.map { $0.isWhitespace || $0 == "/" || $0 == ":" ? "-" : String($0) }.joined()
        return cleaned.isEmpty ? "archivo" : cleaned
    }

    /// The image in `data` as a JPEG, upright, no larger than `side` on its longest side.
    private static func jpeg(of data: Data, side: Int, quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
