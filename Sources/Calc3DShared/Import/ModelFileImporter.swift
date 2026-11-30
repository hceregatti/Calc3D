import Foundation

public struct ImportedFilament: Sendable, Equatable {
    public let type: String?
    public let colorHex: String?
    public let grams: Double
}

/// Estimativas de uma mesa gravadas pelo fatiador.
public struct ImportedPlate: Sendable, Identifiable {
    public let index: Int
    public let weightGrams: Double?
    public let durationSeconds: Double?
    public let filaments: [ImportedFilament]
    public var id: Int { index }
}

/// Impressora e perfil para os quais o projeto foi configurado no fatiador.
public struct ImportedPrinter: Sendable, Equatable {
    public var model: String?
    public var profile: String?
    public var nozzleDiameter: String?
    public var layerHeight: String?
    public var printProfile: String?

    public var isEmpty: Bool { [model, profile, nozzleDiameter, layerHeight, printProfile].allSatisfy { $0 == nil } }
}

public struct ImportedModelData: Sendable {
    public let name: String
    public let weightGrams: Double?
    public let durationSeconds: Double?
    /// Todas as mesas fatiadas do arquivo (vazio em STL ou 3MF sem fatiamento).
    public var plates: [ImportedPlate] = []
    /// Peso estimado pelo volume da malha (só quando o arquivo não traz o peso do fatiador). Aproximação.
    public var estimatedWeight: WeightEstimate? = nil
    /// Impressora configurada no projeto (nil em STL ou quando o 3MF não traz as configurações).
    public var printer: ImportedPrinter? = nil

    /// Mesmos dados, usando só a mesa escolhida.
    public func selecting(_ plate: ImportedPlate) -> ImportedModelData {
        ImportedModelData(name: name, weightGrams: plate.weightGrams, durationSeconds: plate.durationSeconds, plates: plates,
                          estimatedWeight: estimatedWeight, printer: printer)
    }
}

public enum ModelFileImportError: LocalizedError {
    case unsupportedFormat
    case invalidSTL
    case invalid3MF
    case metadataTooLarge

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            "Escolha um arquivo STL ou 3MF."
        case .invalidSTL:
            "O arquivo STL está vazio ou inválido."
        case .invalid3MF:
            "Não foi possível ler este arquivo 3MF."
        case .metadataTooLarge:
            "Os metadados do arquivo 3MF são grandes demais para leitura."
        }
    }
}

/// Reads a model name and explicit slicing estimates without estimating from mesh geometry.
public enum ModelFileImporter {
    private static let maxSliceInfoBytes = 1024 * 1024

    public static func importFile(at url: URL) throws -> ImportedModelData {
        let name = url.deletingPathExtension().lastPathComponent
        switch url.pathExtension.lowercased() {
        case "stl":
            try validateSTL(at: url)
            var data = ImportedModelData(name: name, weightGrams: nil, durationSeconds: nil)
            if let metrics = ModelVolumeEstimator.metricsForSTL(at: url),
               let grams = ModelVolumeEstimator.estimateWeight(metrics: metrics, settings: EstimationSettings()) {
                data.estimatedWeight = WeightEstimate(grams: grams, pieces: 1)
            }
            return data
        case "3mf":
            return try import3MF(at: url, name: name)
        default:
            throw ModelFileImportError.unsupportedFormat
        }
    }

    private static func validateSTL(at url: URL) throws {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard !data.isEmpty else { throw ModelFileImportError.invalidSTL }

        if let text = String(data: data, encoding: .utf8),
           text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("solid"),
           text.lowercased().contains("facet") {
            return
        }

        guard data.count >= 84 else { throw ModelFileImportError.invalidSTL }
        let triangleCount = data[80..<84].enumerated().reduce(UInt32(0)) { value, pair in
            value | (UInt32(pair.element) << (UInt32(pair.offset) * 8))
        }
        let expectedSize = 84 + Int(triangleCount) * 50
        guard triangleCount > 0, expectedSize == data.count else {
            throw ModelFileImportError.invalidSTL
        }
    }

    private static func import3MF(at url: URL, name: String) throws -> ImportedModelData {
        let archive = try openArchive(at: url)
        var data = try readSliceInfo(in: archive, name: name)
        let entries = archive.entryNames
        let settingsData = entries.first { $0.caseInsensitiveCompare("Metadata/project_settings.config") == .orderedSame }
            .flatMap { try? entryData(in: archive, name: $0, maxBytes: 8 * 1024 * 1024) }
        if let settingsData, let printer = ModelVolumeEstimator.printer(from: settingsData), !printer.isEmpty {
            data.printer = printer
        }
        let hasWeight = data.weightGrams != nil || data.plates.contains { $0.weightGrams != nil }
        if !hasWeight {
            let settings = settingsData.map(ModelVolumeEstimator.settings(from:)) ?? EstimationSettings()
            if let (metrics, pieces) = ModelVolumeEstimator.metricsFor3MF(in: archive),
               let grams = ModelVolumeEstimator.estimateWeight(metrics: metrics, settings: settings) {
                data.estimatedWeight = WeightEstimate(grams: grams, pieces: pieces)
            }
        }
        return data
    }

    public static func archiveEntries(at url: URL) throws -> [String] {
        try openArchive(at: url).entryNames
    }

    /// Abre o ZIP; qualquer falha vira `invalid3MF`, como antes com o `unzip`.
    public static func openArchive(at url: URL) throws -> ZipArchive {
        do { return try ZipArchive(contentsOf: url) } catch { throw ModelFileImportError.invalid3MF }
    }

    /// Bytes de uma entrada, recusando as que declaram mais de `maxBytes` (`metadataTooLarge`).
    public static func entryData(in archive: ZipArchive, name: String, maxBytes: Int) throws -> Data {
        guard let size = archive.uncompressedSize(for: name) else { throw ModelFileImportError.invalid3MF }
        guard size <= maxBytes else { throw ModelFileImportError.metadataTooLarge }
        do { return try archive.data(for: name, maxBytes: maxBytes) }
        catch ZipError.entryTooLarge { throw ModelFileImportError.metadataTooLarge }
        catch { throw ModelFileImportError.invalid3MF }
    }

    private static func readSliceInfo(in archive: ZipArchive, name: String) throws -> ImportedModelData {
        let entries = archive.entryNames
        guard entries.contains(where: { $0.caseInsensitiveCompare("3D/3dmodel.model") == .orderedSame }) else {
            throw ModelFileImportError.invalid3MF
        }
        guard let sliceInfoPath = entries.first(where: {
            $0.caseInsensitiveCompare("Metadata/slice_info.config") == .orderedSame
        }) else {
            return ImportedModelData(name: name, weightGrams: nil, durationSeconds: nil)
        }

        let sliceInfo = try entryData(in: archive, name: sliceInfoPath, maxBytes: maxSliceInfoBytes)
        let parser = SliceInfoParser()
        let xml = XMLParser(data: sliceInfo)
        xml.delegate = parser
        guard xml.parse() else { throw ModelFileImportError.invalid3MF }

        let estimatedPlates = parser.plates.filter { ($0.prediction ?? 0) > 0 }
        let plates = estimatedPlates.enumerated().map { offset, plate in
            let weight = plate.filamentWeights.values.reduce(0, +)
            return ImportedPlate(
                index: plate.index ?? offset + 1,
                weightGrams: weight > 0 ? weight : nil,
                durationSeconds: plate.prediction,
                filaments: plate.filaments
            )
        }
        // Com mais de uma mesa fatiada não dá para saber qual vale; a escolha fica com quem usa.
        guard plates.count == 1, let plate = plates.first else {
            return ImportedModelData(name: name, weightGrams: nil, durationSeconds: nil, plates: plates)
        }
        return ImportedModelData(name: name, weightGrams: plate.weightGrams, durationSeconds: plate.durationSeconds, plates: plates)
    }
}

private struct ParsedPlate {
    var index: Int?
    var prediction: Double?
    var filaments: [ImportedFilament] = []
    var filamentWeights: [String: Double] = [:]
}

private final class SliceInfoParser: NSObject, XMLParserDelegate {
    private(set) var plates: [ParsedPlate] = []
    private var currentPlateIndex: Int?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes: [String: String]
    ) {
        switch elementName.lowercased() {
        case "plate":
            plates.append(ParsedPlate())
            currentPlateIndex = plates.indices.last
        case "metadata":
            guard let index = currentPlateIndex else { return }
            switch attributes["key"]?.lowercased() {
            case "prediction":
                if let value = decimal(attributes["value"]), value > 0 { plates[index].prediction = value }
            case "index":
                plates[index].index = attributes["value"].flatMap { Int($0) }
            default:
                break
            }
        case "filament":
            guard let index = currentPlateIndex,
                  let id = attributes["id"],
                  let weight = decimal(attributes["used_g"]), weight > 0 else { return }
            plates[index].filamentWeights[id] = weight
            let type = attributes["type"].flatMap { $0.isEmpty ? nil : $0 }
            let color = attributes["color"].flatMap { $0.isEmpty ? nil : $0 }
            plates[index].filaments.append(ImportedFilament(type: type, colorHex: color, grams: weight))
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName.lowercased() == "plate" { currentPlateIndex = nil }
    }

    private func decimal(_ text: String?) -> Double? {
        guard let text, let value = Double(text), value.isFinite else { return nil }
        return value
    }
}
