import Compression
import Foundation

public enum ZipError: Error, Equatable {
    case notAZip
    case entryNotFound(String)
    case unsupportedMethod(UInt16)
    case corrupted
}

/// Leitor de ZIP em Swift puro (sem `unzip`/`Process`, que não existem no iOS).
/// Lê o diretório central; suporta os métodos 0 (stored) e 8 (deflate) e valida o CRC32.
/// ZIP64 não é suportado: arquivos que o exigem são recusados como `corrupted`.
public struct ZipArchive: Sendable {
    private struct Entry: Sendable {
        let name: String
        let method: UInt16
        let flags: UInt16
        let crc32: UInt32
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    private let data: Data
    private let entries: [Entry]
    private let index: [String: Int]

    public var entryNames: [String] { entries.map(\.name) }

    public init(contentsOf url: URL) throws {
        try self.init(data: try Data(contentsOf: url, options: [.mappedIfSafe]))
    }

    public init(data: Data) throws {
        let data = data.startIndex == 0 ? data : Data(data)
        self.data = data

        // Fim do diretório central: assinatura 0x06054B50, com até 64 KB de comentário depois.
        guard data.count >= 22 else { throw ZipError.notAZip }
        let lowest = max(0, data.count - 22 - 0xFFFF)
        var eocd: Int?
        var position = data.count - 22
        while position >= lowest {
            if Self.u32(data, position) == 0x0605_4B50 { eocd = position; break }
            position -= 1
        }
        guard let eocd else { throw ZipError.notAZip }

        let count = Int(Self.u16(data, eocd + 10))
        let centralSize = Int(Self.u32(data, eocd + 12))
        let centralOffset = Int(Self.u32(data, eocd + 16))
        // Marcadores de ZIP64.
        if count == 0xFFFF || centralSize == 0xFFFF_FFFF || centralOffset == 0xFFFF_FFFF { throw ZipError.corrupted }
        guard centralOffset >= 0, centralOffset + centralSize <= eocd else { throw ZipError.corrupted }

        var entries: [Entry] = []
        var index: [String: Int] = [:]
        var cursor = centralOffset
        for _ in 0..<count {
            guard cursor + 46 <= data.count, Self.u32(data, cursor) == 0x0201_4B50 else { throw ZipError.corrupted }
            let flags = Self.u16(data, cursor + 8)
            let method = Self.u16(data, cursor + 10)
            let crc = Self.u32(data, cursor + 16)
            let compressed = Self.u32(data, cursor + 20)
            let uncompressed = Self.u32(data, cursor + 24)
            let nameLength = Int(Self.u16(data, cursor + 28))
            let extraLength = Int(Self.u16(data, cursor + 30))
            let commentLength = Int(Self.u16(data, cursor + 32))
            let offset = Self.u32(data, cursor + 42)
            if compressed == 0xFFFF_FFFF || uncompressed == 0xFFFF_FFFF || offset == 0xFFFF_FFFF { throw ZipError.corrupted }
            let next = cursor + 46 + nameLength + extraLength + commentLength
            guard next <= data.count else { throw ZipError.corrupted }
            let nameBytes = data[(cursor + 46)..<(cursor + 46 + nameLength)]
            let name = String(data: nameBytes, encoding: .utf8) ?? String(decoding: nameBytes, as: UTF8.self)
            if index[name] == nil { index[name] = entries.count }
            entries.append(Entry(
                name: name, method: method, flags: flags, crc32: crc,
                compressedSize: Int(compressed), uncompressedSize: Int(uncompressed),
                localHeaderOffset: Int(offset)
            ))
            cursor = next
        }
        self.entries = entries
        self.index = index
    }

    /// Tamanho descompactado declarado no diretório central (nil se a entrada não existe).
    public func uncompressedSize(for name: String) -> Int? {
        index[name].map { entries[$0].uncompressedSize }
    }

    public func data(for name: String) throws -> Data {
        guard let position = index[name] else { throw ZipError.entryNotFound(name) }
        let entry = entries[position]
        // Bit 0: criptografado.
        guard entry.flags & 1 == 0 else { throw ZipError.corrupted }
        guard entry.method == 0 || entry.method == 8 else { throw ZipError.unsupportedMethod(entry.method) }

        // Os tamanhos vêm sempre do diretório central (vale também com data descriptor, bit 3).
        let header = entry.localHeaderOffset
        guard header >= 0, header + 30 <= data.count, Self.u32(data, header) == 0x0403_4B50 else { throw ZipError.corrupted }
        let start = header + 30 + Int(Self.u16(data, header + 26)) + Int(Self.u16(data, header + 28))
        let end = start + entry.compressedSize
        guard start <= end, end <= data.count else { throw ZipError.corrupted }
        let payload = data[start..<end]

        let output: Data
        if entry.method == 0 {
            guard entry.compressedSize == entry.uncompressedSize else { throw ZipError.corrupted }
            output = Data(payload)
        } else {
            output = try Self.inflate(payload, expectedSize: entry.uncompressedSize)
        }
        guard Self.crc32(output) == entry.crc32 else { throw ZipError.corrupted }
        return output
    }

    // MARK: Deflate

    private static func inflate(_ payload: Data, expectedSize: Int) throws -> Data {
        guard expectedSize > 0 else { return Data() }
        guard !payload.isEmpty else { throw ZipError.corrupted }
        var output = Data(count: expectedSize)
        let written = output.withUnsafeMutableBytes { destination -> Int in
            payload.withUnsafeBytes { source -> Int in
                guard let destinationBase = destination.bindMemory(to: UInt8.self).baseAddress,
                      let sourceBase = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                // COMPRESSION_ZLIB lê o fluxo deflate bruto (sem cabeçalho zlib).
                return compression_decode_buffer(destinationBase, expectedSize, sourceBase, payload.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else { throw ZipError.corrupted }
        return output
    }

    // MARK: CRC32

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data { c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    // MARK: Leitura little-endian

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset]) | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]) << 16 | UInt32(data[offset + 3]) << 24
    }
}
