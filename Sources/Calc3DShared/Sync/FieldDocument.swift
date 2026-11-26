import Foundation

/// Valor JSON genérico.
///
/// Números são sempre `Double`: inteiros até 2^53 (centavos, contadores) são exatos e
/// um `1` Int e um `1.0` Double viram o mesmo `.number(1)`, então ciclos de
/// decode/encode não geram diferenças espúrias. Inteiros fora de ±2^53 não são suportados: perdem precisão e podem falhar ao decodificar.
public indirect enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        // Double antes de Bool: o decoder rejeita `true` como Double, mas algumas versões
        // aceitam 0/1 como Bool, o que transformaria um Int 1 em `.bool(true)`.
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    /// Constrói a partir de JSON em texto sem depender de coerção do `JSONDecoder`:
    /// booleanos são distinguidos pelo tipo CoreFoundation, nunca pelo valor 0/1.
    init(jsonData: Data) throws {
        let any = try JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed])
        self = JSONValue(foundation: any)
    }

    private init(foundation any: Any) {
        switch any {
        case is NSNull: self = .null
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) }
            else { self = .number(n.doubleValue) }
        case let s as String: self = .string(s)
        case let a as [Any]: self = .array(a.map { JSONValue(foundation: $0) })
        case let o as [String: Any]: self = .object(o.mapValues { JSONValue(foundation: $0) })
        default: self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let d):
            // Inteiros exatos saem sem expoente/ponto, para que `Int` os decodifique.
            if d.rounded() == d, abs(d) <= 9_007_199_254_740_992 { try c.encode(Int64(d)) }
            else { try c.encode(d) }
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

/// Documento único (ex.: `ShopSettings`, `CompanyProfile`) com carimbo por campo de
/// nível superior: editar o nome num aparelho e o telefone noutro preserva os dois.
///
/// Regras de `merge`: por campo, vence o carimbo mais novo; em empate, vence o valor
/// cujo JSON (chaves ordenadas) é maior byte a byte, o que é determinístico e
/// independente da ordem dos argumentos. Chaves presentes só de um lado são mantidas
/// (união). Em `init(_:previous:now:)`, só as chaves em `clearableKeys` (opcionais do
/// tipo, que `nil` omite do JSON) que somem viram `.null` com carimbo novo e assim se
/// propagam. Qualquer outra chave de `previous` ausente da codificação (campo de um app
/// mais novo, ou removido do tipo) é mantida intacta, com valor e carimbo.
public struct FieldDocument: Codable, Equatable, Sendable {
    public var values: [String: JSONValue]
    public var stamps: [String: Date]

    /// Opcionais de `ShopSettings` e de `CompanyProfile` (um teste confere a lista).
    public static let settingsClearableKeys: Set<String> = ["defaultFilamentID"]
    public static let companyClearableKeys: Set<String> = ["logoImageID"]

    public init<T: Encodable>(_ value: T, previous: FieldDocument?, now: Date, clearableKeys: Set<String> = []) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let data = try enc.encode(value)
        guard case .object(var fresh) = try JSONValue(jsonData: data) else {
            throw EncodingError.invalidValue(value, .init(codingPath: [], debugDescription: "FieldDocument exige um objeto JSON"))
        }
        // Opcional limpo (nil não é codificado): tombstone `.null`. Outras chaves ausentes
        // de `previous` são preservadas abaixo, sem alteração.
        var kept: [String: (JSONValue, Date)] = [:]
        if let previous {
            for (k, v) in previous.values where fresh[k] == nil {
                if clearableKeys.contains(k) { fresh[k] = .null }
                else if let s = previous.stamps[k] { kept[k] = (v, s) }
            }
        }
        var st: [String: Date] = [:]
        for (k, v) in fresh {
            if let previous, let old = previous.values[k], old == v, let s = previous.stamps[k] { st[k] = s }
            else { st[k] = now }
        }
        for (k, (v, s)) in kept { fresh[k] = v; st[k] = s }
        values = fresh
        stamps = st
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        // `.null` é omitido: equivale a chave ausente e usa o padrão do tipo.
        let obj = values.filter { $0.value != .null }
        let data = try JSONEncoder().encode(JSONValue.object(obj))
        return try JSONDecoder().decode(T.self, from: data)
    }

    public static func merge(_ a: FieldDocument, _ b: FieldDocument) -> FieldDocument {
        var out = FieldDocument(values: [:], stamps: [:])
        for key in Set(a.values.keys).union(b.values.keys) {
            let va = a.values[key], vb = b.values[key]
            let sa = a.stamps[key] ?? .distantPast, sb = b.stamps[key] ?? .distantPast
            let pickA: Bool
            switch (va, vb) {
            case (nil, _): pickA = false
            case (_, nil): pickA = true
            case (let x?, let y?):
                if sa != sb { pickA = sa > sb }
                else { pickA = bytes(x).lexicographicallyPrecedes(bytes(y)) == false }
            }
            out.values[key] = pickA ? va : vb
            out.stamps[key] = pickA ? sa : sb
        }
        return out
    }

    private init(values: [String: JSONValue], stamps: [String: Date]) {
        self.values = values
        self.stamps = stamps
    }

    private static func bytes(_ v: JSONValue) -> [UInt8] {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return Array((try? enc.encode(v)) ?? Data())
    }
}
