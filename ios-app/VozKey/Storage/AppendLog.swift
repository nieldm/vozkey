import Foundation

/// A file of records, one JSON line each, that grows by appending until `replace` rewrites it.
/// Protected until the first unlock after boot, so dictating with the phone locked still records.
final class AppendLog<Record: Codable> {
    let url: URL

    init(url: URL) { self.url = url }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Every record in order. A line that does not decode (cut short by a crash) is skipped.
    func records() -> [Record] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(Record.self, from: $0) }
    }

    func append(_ record: Record) throws {
        guard exists else { return try replace(with: [record]) }
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        var line = try JSONEncoder().encode(record) + [UInt8(ascii: "\n")]
        if try handle.seekToEnd() > 0 {
            try handle.seek(toOffset: handle.offsetInFile - 1)
            if try handle.read(upToCount: 1) != Data([UInt8(ascii: "\n")]) { line.insert(UInt8(ascii: "\n"), at: 0) }
        }
        try handle.write(contentsOf: line)
    }

    func replace(with records: [Record]) throws {
        let encoder = JSONEncoder()
        let lines = try records.map { try encoder.encode($0) + [UInt8(ascii: "\n")] }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(lines.joined()).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
