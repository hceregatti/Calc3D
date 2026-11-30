import Foundation
import Testing
import Calc3DShared

struct ImportTests {
    private func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "calc3d-import-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: ZIP mínimo (método "stored") para montar o 3MF no teste

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    private func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in data { c = Self.crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    private func le<T: FixedWidthInteger>(_ v: T) -> Data {
        withUnsafeBytes(of: v.littleEndian) { Data($0) }
    }

    private func makeZip(_ files: [(String, String)]) -> Data {
        var out = Data()
        var central = Data()
        for (name, text) in files {
            let nameData = Data(name.utf8)
            let body = Data(text.utf8)
            let crc = crc32(body)
            let offset = UInt32(out.count)
            out += le(UInt32(0x0403_4B50)) + le(UInt16(20)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0))
            out += le(crc) + le(UInt32(body.count)) + le(UInt32(body.count)) + le(UInt16(nameData.count)) + le(UInt16(0))
            out += nameData + body
            central += le(UInt32(0x0201_4B50)) + le(UInt16(20)) + le(UInt16(20)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0))
            central += le(crc) + le(UInt32(body.count)) + le(UInt32(body.count)) + le(UInt16(nameData.count))
            central += le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt32(0)) + le(offset) + nameData
        }
        let centralOffset = UInt32(out.count)
        out += central
        out += le(UInt32(0x0605_4B50)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(files.count)) + le(UInt16(files.count))
        out += le(UInt32(central.count)) + le(centralOffset) + le(UInt16(0))
        return out
    }

    // MARK: Cubo STL binário

    private func cubeSTL(side: Float) -> Data {
        let verts: [SIMD3<Float>] = (0..<8).map { i in
            SIMD3(Float(i & 1) * side, Float((i >> 1) & 1) * side, Float((i >> 2) & 1) * side)
        }
        let center = SIMD3<Float>(repeating: side / 2)
        let quads = [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]
        var tris: [[Int]] = []
        for q in quads {
            for t in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]] {
                let a = verts[t[0]], b = verts[t[1]], c = verts[t[2]]
                let n = SIMD3<Float>(
                    (b.y - a.y) * (c.z - a.z) - (b.z - a.z) * (c.y - a.y),
                    (b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z),
                    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x))
                let outward = n.x * (a.x - center.x) + n.y * (a.y - center.y) + n.z * (a.z - center.z) > 0
                tris.append(outward ? t : [t[0], t[2], t[1]])
            }
        }
        var data = Data(count: 80)
        data += le(UInt32(tris.count))
        for t in tris {
            data += Data(count: 12)
            for i in t {
                for f in [verts[i].x, verts[i].y, verts[i].z] { data += le(f.bitPattern) }
            }
            data += le(UInt16(0))
        }
        return data
    }

    // MARK: Testes

    @Test func importsSlicedThreeMF() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let sliceInfo = """
        <?xml version="1.0" encoding="UTF-8"?>
        <config>
          <plate>
            <metadata key="index" value="1"/>
            <metadata key="prediction" value="5400"/>
            <filament id="1" type="PLA" color="#FF0000" used_m="3" used_g="12.5"/>
            <filament id="2" type="PETG" color="#00FF00" used_m="1" used_g="2.5"/>
          </plate>
        </config>
        """
        let zip = makeZip([
            ("3D/3dmodel.model", "<model/>"),
            ("Metadata/slice_info.config", sliceInfo),
        ])
        let url = dir.appending(path: "Suporte.3mf")
        try zip.write(to: url)

        let data = try ModelFileImporter.importFile(at: url)
        #expect(data.name == "Suporte")
        #expect(data.weightGrams == 15.0)
        #expect(data.durationSeconds == 5400)
        #expect(data.plates.count == 1)
        let filaments = try #require(data.plates.first?.filaments)
        #expect(filaments.map(\.grams).sorted() == [2.5, 12.5])
        #expect(Set(filaments.compactMap(\.type)) == ["PLA", "PETG"])
        #expect(Set(filaments.compactMap(\.colorHex)) == ["#FF0000", "#00FF00"])
    }

    @Test func estimatesWeightFromSTLVolume() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "cubo.stl")
        try cubeSTL(side: 20).write(to: url)

        let data = try ModelFileImporter.importFile(at: url)
        #expect(data.weightGrams == nil)
        let estimate = try #require(data.estimatedWeight)
        #expect(estimate.pieces == 1)

        // Fórmula do README: casca maciça (área x 0,9 mm de parede) + miolo com 15% de preenchimento, PLA 1,24 g/cm³.
        let volume = 20.0 * 20 * 20
        let area = 6.0 * 20 * 20
        let shell = min(volume, area * 0.9)
        let expected = (shell + (volume - shell) * 0.15) / 1000 * 1.24
        #expect(abs(estimate.grams - expected) < 1e-6)
    }

    @Test func rejectsInvalidFile() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let badSTL = dir.appending(path: "ruim.stl")
        try Data("isto não é um STL".utf8).write(to: badSTL)
        #expect(throws: ModelFileImportError.self) { try ModelFileImporter.importFile(at: badSTL) }

        let bad3MF = dir.appending(path: "ruim.3mf")
        try Data("não é um zip".utf8).write(to: bad3MF)
        #expect(throws: ModelFileImportError.self) { try ModelFileImporter.importFile(at: bad3MF) }

        let other = dir.appending(path: "texto.txt")
        try Data("x".utf8).write(to: other)
        #expect(throws: ModelFileImportError.self) { try ModelFileImporter.importFile(at: other) }
    }
}
