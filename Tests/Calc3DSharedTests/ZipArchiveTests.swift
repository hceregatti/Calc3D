import Compression
import Foundation
import Testing
import Calc3DShared

struct ZipArchiveTests {
    private func fixture(_ name: String, _ ext: String) throws -> URL {
        try #require(FixtureLoader.url(name, ext))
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
        #expect(try zip.data(for: "a/b.txt", maxBytes: 1024) == body)
    }

    @Test func readsDeflatedEntry() throws {
        let url = try fixture("sample-deflate", "zip")
        #expect(centralMethods(try Data(contentsOf: url)) == [8, 8])

        let zip = try ZipArchive(contentsOf: url)
        #expect(zip.entryNames == ["big.txt", "Metadata/slice_info.config"])
        let big = try zip.data(for: "big.txt", maxBytes: 1 << 20)
        #expect(big == Data(String(repeating: "linha repetitiva do calc3d\n", count: 200).utf8))
        let info = String(decoding: try zip.data(for: "Metadata/slice_info.config", maxBytes: 1 << 20), as: UTF8.self)
        #expect(info.contains("prediction"))
    }

    @Test func rejectsNonZip() {
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: Data("não é um zip".utf8)) }
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: Data()) }
    }

    @Test func missingEntryThrows() throws {
        let body = Data("x".utf8)
        let zip = try ZipArchive(data: makeStoredZip(name: "a.txt", body: body, crc: crc32(body)))
        #expect(throws: ZipError.entryNotFound("nao-existe.txt")) { try zip.data(for: "nao-existe.txt", maxBytes: 1024) }
    }

    @Test func badCRCThrows() throws {
        let body = Data("conteúdo".utf8)
        let zip = try ZipArchive(data: makeStoredZip(name: "a.txt", body: body, crc: crc32(body) ^ 1))
        #expect(throws: ZipError.corrupted) { try zip.data(for: "a.txt", maxBytes: 1024) }
    }

    // MARK: Casos hostis

    private struct Spec {
        var name = "a.txt"
        var payload = Data()
        var method: UInt16 = 0
        var flags: UInt16 = 0
        var crc: UInt32 = 0
        var compressed: UInt32? = nil
        var uncompressed: UInt32 = 0
        var localOffset: UInt32 = 0
        var centralOffsetDelta: UInt32 = 0
        var dataDescriptor = false
    }

    /// ZIP com uma entrada em que cada campo pode ser falseado.
    private func rawZip(_ spec: Spec) -> Data {
        let nameData = Data(spec.name.utf8)
        let compressed = spec.compressed ?? UInt32(spec.payload.count)
        var out = Data()
        // Com data descriptor (bit 3), o cabeçalho local traz CRC e tamanhos zerados.
        let local = spec.dataDescriptor
        out += le(UInt32(0x0403_4B50)) + le(UInt16(20)) + le(spec.flags) + le(spec.method) + le(UInt16(0)) + le(UInt16(0))
        out += le(local ? 0 : spec.crc) + le(local ? 0 : compressed) + le(local ? 0 : spec.uncompressed)
        out += le(UInt16(nameData.count)) + le(UInt16(0)) + nameData + spec.payload
        if local { out += le(UInt32(0x0807_4B50)) + le(spec.crc) + le(compressed) + le(spec.uncompressed) }
        var central = Data()
        central += le(UInt32(0x0201_4B50)) + le(UInt16(20)) + le(UInt16(20)) + le(spec.flags) + le(spec.method) + le(UInt16(0)) + le(UInt16(0))
        central += le(spec.crc) + le(compressed) + le(spec.uncompressed) + le(UInt16(nameData.count))
        central += le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt32(0)) + le(spec.localOffset) + nameData
        let centralOffset = UInt32(out.count) + spec.centralOffsetDelta
        out += central
        out += le(UInt32(0x0605_4B50)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(1)) + le(UInt16(1))
        out += le(UInt32(central.count)) + le(centralOffset) + le(UInt16(0))
        return out
    }

    private func rawDeflate(_ plain: Data) -> Data {
        var buffer = [UInt8](repeating: 0, count: plain.count + 1024)
        let size = plain.withUnsafeBytes {
            compression_encode_buffer(&buffer, buffer.count, $0.bindMemory(to: UInt8.self).baseAddress!, plain.count, nil, COMPRESSION_ZLIB)
        }
        return Data(buffer[0..<size])
    }

    private let plain = Data(String(repeating: "abcdefgh", count: 5000).utf8)

    private func deflateSpec() -> Spec {
        let payload = rawDeflate(plain)
        return Spec(payload: payload, method: 8, crc: crc32(plain), uncompressed: UInt32(plain.count))
    }

    @Test func rawDeflateHelperRoundTrips() throws {
        let zip = try ZipArchive(data: rawZip(deflateSpec()))
        #expect(try zip.data(for: "a.txt", maxBytes: 1 << 20) == plain)
    }

    @Test func truncatedArchiveThrows() throws {
        let full = rawZip(deflateSpec())
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: full.prefix(full.count - 10)) }
    }

    @Test func centralDirectoryOffsetOutOfRangeThrows() {
        var spec = deflateSpec()
        spec.centralOffsetDelta = 100_000
        #expect(throws: ZipError.corrupted) { try ZipArchive(data: rawZip(spec)) }
    }

    @Test func localHeaderOffsetOutOfRangeThrows() throws {
        var spec = deflateSpec()
        spec.localOffset = 1_000_000
        let zip = try ZipArchive(data: rawZip(spec))
        #expect(throws: ZipError.corrupted) { try zip.data(for: "a.txt", maxBytes: 1 << 20) }
    }

    @Test func encryptedEntryThrows() throws {
        var spec = deflateSpec()
        spec.flags = 1
        let zip = try ZipArchive(data: rawZip(spec))
        #expect(throws: ZipError.corrupted) { try zip.data(for: "a.txt", maxBytes: 1 << 20) }
    }

    @Test func zip64MarkerThrows() {
        var spec = deflateSpec()
        spec.uncompressed = 0xFFFF_FFFF
        #expect(throws: ZipError.corrupted) { try ZipArchive(data: rawZip(spec)) }
    }

    @Test func unsupportedMethodThrows() throws {
        var spec = deflateSpec()
        spec.method = 99
        let zip = try ZipArchive(data: rawZip(spec))
        #expect(throws: ZipError.unsupportedMethod(99)) { try zip.data(for: "a.txt", maxBytes: 1 << 20) }
    }

    @Test func declaredSizeLargerThanRealThrows() throws {
        var spec = deflateSpec()
        spec.uncompressed = UInt32(plain.count + 500)
        let zip = try ZipArchive(data: rawZip(spec))
        #expect(throws: ZipError.corrupted) { try zip.data(for: "a.txt", maxBytes: 1 << 20) }
    }

    @Test func declaredSizeSmallerThanRealThrows() throws {
        var spec = deflateSpec()
        spec.uncompressed = UInt32(plain.count - 500)
        let zip = try ZipArchive(data: rawZip(spec))
        #expect(throws: ZipError.corrupted) { try zip.data(for: "a.txt", maxBytes: 1 << 20) }
    }

    @Test func storedSizeMismatchThrows() throws {
        let body = Data("abc".utf8)
        let zip = try ZipArchive(data: rawZip(Spec(payload: body, crc: crc32(body), uncompressed: 300_000_000)))
        #expect(throws: ZipError.corrupted) { try zip.data(for: "a.txt", maxBytes: 1 << 30) }
    }

    @Test func declaredSizeAboveMaxBytesThrowsWithoutAllocating() throws {
        var spec = deflateSpec()
        spec.uncompressed = 300 * 1024 * 1024
        let zip = try ZipArchive(data: rawZip(spec))
        let start = Date()
        #expect(throws: ZipError.entryTooLarge) { try zip.data(for: "a.txt", maxBytes: 8 * 1024 * 1024) }
        #expect(Date().timeIntervalSince(start) < 1)
        // Mesmo com limite alto, declarar muito e entregar pouco falha sem alocar o declarado.
        #expect(throws: ZipError.corrupted) { try zip.data(for: "a.txt", maxBytes: 1 << 30) }
    }

    @Test func importerMapsOversizedEntryToMetadataTooLarge() throws {
        var spec = deflateSpec()
        spec.name = "3D/3dmodel.model"
        spec.uncompressed = 300 * 1024 * 1024
        let zip = try ZipArchive(data: rawZip(spec))
        #expect(throws: ModelFileImportError.self) {
            try ModelFileImporter.entryData(in: zip, name: "3D/3dmodel.model", maxBytes: 1024)
        }
    }

    @Test func duplicateNamesFirstWins() throws {
        let first = Data("primeiro".utf8)
        let single = rawZip(Spec(payload: first, crc: crc32(first), uncompressed: UInt32(first.count)))
        // Monta dois registros centrais com o mesmo nome: o segundo aponta para a mesma entrada local,
        // mas com CRC errado; vale o primeiro.
        var bad = Spec(payload: first, crc: crc32(first) ^ 1, uncompressed: UInt32(first.count))
        bad.name = "a.txt"
        let centralOf: (Spec) -> Data = { spec in
            let raw = self.rawZip(spec)
            let start = raw.range(of: self.le(UInt32(0x0201_4B50)))!.lowerBound
            let end = raw.range(of: self.le(UInt32(0x0605_4B50)))!.lowerBound
            return raw[start..<end]
        }
        let localEnd = single.range(of: le(UInt32(0x0201_4B50)))!.lowerBound
        var out = Data(single[0..<localEnd])
        let central = centralOf(Spec(payload: first, crc: crc32(first), uncompressed: UInt32(first.count))) + centralOf(bad)
        let centralOffset = UInt32(out.count)
        out += central
        out += le(UInt32(0x0605_4B50)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(2)) + le(UInt16(2))
        out += le(UInt32(central.count)) + le(centralOffset) + le(UInt16(0))
        let zip = try ZipArchive(data: out)
        #expect(zip.entryNames == ["a.txt", "a.txt"])
        #expect(try zip.data(for: "a.txt", maxBytes: 1024) == first)
    }

    @Test func dataDescriptorEntryReadsUsingCentralSizes() throws {
        var spec = deflateSpec()
        spec.flags = 8
        spec.dataDescriptor = true
        let zip = try ZipArchive(data: rawZip(spec))
        #expect(try zip.data(for: "a.txt", maxBytes: 1 << 20) == plain)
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

    #if os(macOS)
    // Só no macOS: lê o código-fonte do repositório por #filePath, que não existe no simulador iOS.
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
    #endif
}
