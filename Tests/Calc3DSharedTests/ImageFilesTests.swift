import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import Calc3DShared

struct ImageFilesTests {
    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "calc3d-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    /// Cria uma imagem sintética em memória (sem fixtures binárias).
    private func makeImage(width: Int, height: Int, alpha: Bool, type: UTType) throws -> Data {
        let info = alpha ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info.rawValue
        ))
        context.setFillColor(red: 0.8, green: 0.2, blue: 0.1, alpha: alpha ? 0.5 : 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let out = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))
        return out as Data
    }

    private func info(of data: Data) throws -> (w: Int, h: Int, type: String) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        return (
            props[kCGImagePropertyPixelWidth] as? Int ?? 0,
            props[kCGImagePropertyPixelHeight] as? Int ?? 0,
            CGImageSourceGetType(source) as String? ?? ""
        )
    }

    @Test func importDownscalesProductTo1200px() throws {
        let files = ImageFiles(directory: tempDir())
        let id = try #require(files.importImage(data: makeImage(width: 3000, height: 2000, alpha: false, type: .jpeg), kind: .product))
        let result = try info(of: try #require(files.data(for: id)))
        #expect(max(result.w, result.h) == 1200)
        #expect(result.type == UTType.jpeg.identifier)
        #expect(files.exists(id))
    }

    @Test func importFromURLWorks() throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let src = dir.appending(path: "foto.jpg")
        try makeImage(width: 400, height: 300, alpha: false, type: .jpeg).write(to: src)
        let files = ImageFiles(directory: dir.appending(path: "Images"))
        let id = try #require(files.importImage(from: src, kind: .product))
        #expect(files.allIDs() == [id])
    }

    @Test func logoWithAlphaStaysPNG() throws {
        let files = ImageFiles(directory: tempDir())
        let id = try #require(files.importImage(data: makeImage(width: 1600, height: 900, alpha: true, type: .png), kind: .logo))
        let result = try info(of: try #require(files.data(for: id)))
        #expect(result.type == UTType.png.identifier)
        #expect(max(result.w, result.h) == 800)
    }

    @Test func pruneRemovesUnreferenced() throws {
        let files = ImageFiles(directory: tempDir())
        let data = try makeImage(width: 100, height: 100, alpha: false, type: .jpeg)
        let keep = try #require(files.importImage(data: data, kind: .product))
        let drop = try #require(files.importImage(data: data, kind: .product))
        files.prune(keeping: [keep])
        #expect(files.exists(keep))
        #expect(!files.exists(drop))
        #expect(files.allIDs() == [keep])
    }

    @Test func writeStoresRawBytesAndInvalidDataFails() throws {
        let files = ImageFiles(directory: tempDir())
        let id = UUID()
        files.write(Data([1, 2, 3]), id: id)
        #expect(files.data(for: id) == Data([1, 2, 3]))
        #expect(files.importImage(data: Data([1, 2, 3]), kind: .product) == nil)
    }
}
