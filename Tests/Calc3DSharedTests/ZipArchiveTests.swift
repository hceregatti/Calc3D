import Foundation
import Testing
import Calc3DShared

struct ZipArchiveTests {
    private func fixture(_ name: String, _ ext: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    }

    private func le<T: FixedWidthInteger>(_ v: T) -> Data {
        withUnsafeBytes(of: v.littleEndian) { Data($0) }
    }

    private func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in data {
            c ^= UInt32(b)
            for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        }
        return c ^ 0xFFFF_FFFF
    }

    /// ZIP "stored" mínimo com uma entrada; `crc` permite montar um CRC errado.
    private func makeStoredZip(name: String, body: Data, crc: UInt32) -> Data {
        let nameData = Data(name.utf8)
        var out = Data()
        out += le(UInt32(0x0403_4B50)) + le(UInt16(20)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0))
        out += le(crc) + le(UInt32(body.count)) + le(UInt32(body.count)) + le(UInt16(nameData.count)) + le(UInt16(0))
        out += nameData + body
        var central = Data()
        central += le(UInt32(0x0201_4B50)) + le(UInt16(20)) + le(UInt16(20)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0))
        central += le(crc) + le(UInt32(body.count)) + le(UInt32(body.count)) + le(UInt16(nameData.count))
        central += le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt32(0)) + le(UInt32(0)) + nameData
        let centralOffset = UInt32(out.count)
        out += central
        out += le(UInt32(0x0605_4B50)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(1)) + le(UInt16(1))
        out += le(UInt32(central.count)) + le(centralOffset) + le(UInt16(0))
        return out
    }

    /// Métodos de compressão declarados no diretório central.
    private func centralMethods(_ data: Data) -> [UInt16] {
        var methods: [UInt16] = []
        let bytes = [UInt8](data)
        var i = 0
        while i + 12 < bytes.count {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x01, bytes[i + 3] == 0x02 {
                methods.append(UInt16(bytes[i + 10]) | UInt16(bytes[i + 11]) << 8)
            }
            i += 1
        }
        return methods
    }

    @Test func readsStoredEntry() throws {
        let body = Data("olá, calc3d".utf8)
        let zip = try ZipArchive(data: makeStoredZip(name: "a/b.txt", body: body, crc: crc32(body)))
        #expect(zip.entryNames == ["a/b.txt"])
        #expect(try zip.data(for: "a/b.txt") == body)
    }

    @Test func readsDeflatedEntry() throws {
        let url = try fixture("sample-deflate", "zip")
        #expect(centralMethods(try Data(contentsOf: url)) == [8, 8])

        let zip = try ZipArchive(contentsOf: url)
        #expect(zip.entryNames == ["big.txt", "Metadata/slice_info.config"])
        let big = try zip.data(for: "big.txt")
        #expect(big == Data(String(repeating: "linha repetitiva do calc3d\n", count: 200).utf8))
        let info = String(decoding: try zip.data(for: "Metadata/slice_info.config"), as: UTF8.self)
        #expect(info.contains("prediction"))
    }

    @Test func rejectsNonZip() {
        #expect(throws: ZipError.self) { try ZipArchive(data: Data("não é um zip".utf8)) }
        #expect(throws: ZipError.self) { try ZipArchive(data: Data()) }
    }

    @Test func missingEntryThrows() throws {
        let body = Data("x".utf8)
        let zip = try ZipArchive(data: makeStoredZip(name: "a.txt", body: body, crc: crc32(body)))
        #expect(throws: ZipError.self) { try zip.data(for: "nao-existe.txt") }
    }

    @Test func badCRCThrows() throws {
        let body = Data("conteúdo".utf8)
        let zip = try ZipArchive(data: makeStoredZip(name: "a.txt", body: body, crc: crc32(body) ^ 1))
        #expect(throws: ZipError.self) { try zip.data(for: "a.txt") }
    }

    @Test func importsRealisticThreeMFWithDeflate() throws {
        let url = try fixture("sample-sliced", "3mf")
        #expect(centralMethods(try Data(contentsOf: url)) == [8, 8])
        let data = try ModelFileImporter.importFile(at: url)
        #expect(data.name == "sample-sliced")
        #expect(data.weightGrams == 10.0)
        #expect(data.durationSeconds == 3600)
        #expect(data.plates.count == 1)
    }

    @Test func noProcessUsageInShared() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/Calc3DShared", directoryHint: .isDirectory)
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var scanned = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            scanned += 1
            #expect(!text.contains("Process()"), "Process() em \(file.lastPathComponent)")
            #expect(!text.contains("NSTask"), "NSTask em \(file.lastPathComponent)")
        }
        #expect(scanned > 0)
    }
}
