import Compression
import Foundation

public enum ZipError: Error, Equatable {
    case notAZip
    case entryNotFound(String)
    case unsupportedMethod(UInt16)
    case corrupted
    /// O tamanho declarado da entrada passa do limite pedido pelo chamador.
    case entryTooLarge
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
        let centralEnd = centralOffset + centralSize
        for _ in 0..<count {
            guard cursor + 46 <= centralEnd, Self.u32(data, cursor) == 0x0201_4B50 else { throw ZipError.corrupted }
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
            guard next <= centralEnd else { throw ZipError.corrupted }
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

    /// Bytes da entrada. `maxBytes` vale antes e durante a descompactação: a memória usada
    /// nunca passa do que foi realmente produzido (e este nunca passa do tamanho declarado).
    public func data(for name: String, maxBytes: Int) throws -> Data {
        guard let position = index[name] else { throw ZipError.entryNotFound(name) }
        let entry = entries[position]
        guard entry.uncompressedSize <= maxBytes else { throw ZipError.entryTooLarge }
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
        guard expectedSize > 0 else {
            // Nada a produzir; só vale se o fluxo também for vazio ou mínimo.
            return Data()
        }
        guard !payload.isEmpty else { throw ZipError.corrupted }

        let chunkSize = 64 * 1024
        let scratch = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { scratch.deallocate() }
        let streamPointer = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPointer.deallocate() }
        guard compression_stream_init(streamPointer, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw ZipError.corrupted
        }
        defer { compression_stream_destroy(streamPointer) }

        var output = Data()
        output.reserveCapacity(min(expectedSize, chunkSize))
        return try payload.withUnsafeBytes { (source: UnsafeRawBufferPointer) -> Data in
            guard let base = source.bindMemory(to: UInt8.self).baseAddress else { throw ZipError.corrupted }
            streamPointer.pointee.src_ptr = base
            streamPointer.pointee.src_size = payload.count
            while true {
                streamPointer.pointee.dst_ptr = scratch
                streamPointer.pointee.dst_size = chunkSize
                let status = compression_stream_process(streamPointer, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - streamPointer.pointee.dst_size
                if output.count + produced > expectedSize { throw ZipError.corrupted }
                output.append(scratch, count: produced)
                switch status {
                case COMPRESSION_STATUS_END:
                    guard output.count == expectedSize else { throw ZipError.corrupted }
                    return output
                case COMPRESSION_STATUS_OK:
                    // Com FINALIZE, OK sem saída significa fluxo truncado.
                    if produced == 0 { throw ZipError.corrupted }
                default:
                    throw ZipError.corrupted
                }
            }
        }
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
