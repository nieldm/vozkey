import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import VozKey

/// What is picked in a chat to send to an Agente: photos as JPEGs no larger than they need, files as they are,
/// names that paste as one word, and nothing past 8 MB.
struct ChatFileTests {
    /// A plain `width`×`height` PNG.
    static func png(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    static func size(_ data: Data) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }

    @Test func aPhotoBecomesAJPEGNoLargerThanItsSideWithAThumbnail() throws {
        let photo = try ChatFile.photo(try Self.png(width: 4000, height: 3000), date: Date(timeIntervalSince1970: 0))
        #expect(photo.name.hasPrefix("foto-") && photo.name.hasSuffix(".jpg") && !photo.name.contains(" "))
        #expect(Self.size(photo.data).map { $0.0 == ChatFile.photoSide && $0.1 == 1536 } == true)
        #expect(photo.isImage)
        #expect(Self.size(try #require(photo.thumbnail)).map { max($0.0, $0.1) } == ChatFile.thumbnailSide)
    }

    @Test func notAnImageIsUnreadable() {
        #expect(throws: ChatFile.Problem.unreadable) { try ChatFile.photo(Data("hola".utf8)) }
    }

    @Test func aFileKeepsItsBytesAndANameWithoutSpaces() throws {
        let file = try ChatFile.file(named: "notas de hoy: v2.txt", data: Data("hola".utf8))
        #expect(file.name == "notas-de-hoy--v2.txt")
        #expect(file.data == Data("hola".utf8))
        #expect(!file.isImage)
        let image = try ChatFile.file(named: "captura.png", data: try Self.png(width: 400, height: 200))
        #expect(image.isImage)
    }

    @Test func pastEightMegabytesIsTooBig() {
        #expect(throws: ChatFile.Problem.tooBig) {
            try ChatFile.file(named: "grande.bin", data: Data(count: ChatFile.maxBytes + 1))
        }
    }
}
