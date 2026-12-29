import Foundation

/// Decodes Yandex Music IDs that may arrive as JSON strings, integers, or doubles.
struct FlexibleID: Codable, Hashable, Sendable, CustomStringConvertible {
    let rawValue: String

    var description: String { rawValue }

    init(_ value: String) {
        self.rawValue = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            self.rawValue = str
        } else if let intVal = try? container.decode(Int64.self) {
            self.rawValue = String(intVal)
        } else if let doubleVal = try? container.decode(Double.self) {
            if doubleVal.rounded() == doubleVal {
                self.rawValue = String(Int64(doubleVal))
            } else {
                self.rawValue = String(doubleVal)
            }
        } else {
            self.rawValue = ""
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Safe lossy array wrapper so a single malformed element never fails the entire response.
struct LossyArray<Element: Decodable>: Decodable {
    let elements: [Element]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [Element] = []
        while !container.isAtEnd {
            if let element = try? container.decode(Element.self) {
                decoded.append(element)
            } else {
                _ = try? container.decode(DummyDecodable.self)
            }
        }
        self.elements = decoded
    }
}

private struct DummyDecodable: Decodable {}

/// Lightweight dynamic JSON container for parsing irregular Yandex/Genius payloads safely.
enum JSONValue: Decodable, Sendable {
    case string(String)
    case number(Double)
    case int(Int64)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int64.self) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .number(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            self = .null
        }
    }

    var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .number(let d):
            return d.rounded() == d ? String(Int64(d)) : String(d)
        default: return nil
        }
    }

    var strictString: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var intValue: Int64? {
        switch self {
        case .int(let i): return i
        case .number(let d): return Int64(d)
        case .string(let s): return Int64(s)
        default: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .number(let d): return d
        case .int(let i): return Double(i)
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let arr) = self { return arr }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let obj) = self { return obj }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let dict) = self {
            return dict[key]
        }
        return nil
    }

    subscript(index: Int) -> JSONValue? {
        if case .array(let arr) = self, index >= 0, index < arr.count {
            return arr[index]
        }
        return nil
    }

    func string(at path: [String]) -> String? {
        var current: JSONValue = self
        for key in path {
            guard let next = current[key] else { return nil }
            current = next
        }
        return current.strictString
    }
}
