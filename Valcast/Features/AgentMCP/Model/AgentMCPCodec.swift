import Foundation

/// Pure conversion and argument-reading helpers shared by the local MCP server and tests.
enum AgentMCPCodec {
    static func toSettingsFileJSON(_ value: JSONValue) -> SettingsFileJSON {
        switch value {
        case .null: .null
        case .bool(let flag): .bool(flag)
        case .number(let number): .number(number)
        case .string(let text): .string(text)
        case .array(let items): .array(items.map(toSettingsFileJSON))
        case .object(let map):
            .object(
                map.sorted { $0.key < $1.key }.map {
                    SettingsFileJSON.Member(key: $0.key, value: toSettingsFileJSON($0.value))
                })
        }
    }

    static func fromSettingsFileJSON(_ value: SettingsFileJSON) -> JSONValue {
        switch value {
        case .null: .null
        case .bool(let flag): .bool(flag)
        case .number(let number): .number(number)
        case .string(let text): .string(text)
        case .array(let items): .array(items.map(fromSettingsFileJSON))
        case .object(let members):
            .object(
                Dictionary(
                    members.map { ($0.key, fromSettingsFileJSON($0.value)) },
                    uniquingKeysWith: { _, latest in latest }))
        }
    }

    static func encode<Value: Encodable>(_ value: Value) -> JSONValue {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value), let json = JSONValue(data: data) else {
            return .null
        }
        return json
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from value: JSONValue) -> Value? {
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: value.jsonObject, options: [.fragmentsAllowed])
        else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    /// Flattens nested `{"section": {"key": val}}` and flat `{"section.key": val}` maps.
    static func flattenSettingsMap(_ input: [String: JSONValue]) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for (key, value) in input {
            if !key.contains("."), let nested = value.objectValue {
                for (childKey, childValue) in nested {
                    result["\(key).\(childKey)"] = childValue
                }
            } else {
                result[key] = value
            }
        }
        return result
    }

    static func string(_ key: String, in args: [String: JSONValue]) -> String? {
        args[key]?.stringValue
    }

    static func bool(_ key: String, in args: [String: JSONValue]) -> Bool? {
        args[key]?.boolValue
    }

    static func int(_ key: String, in args: [String: JSONValue]) -> Int? {
        args[key]?.intValue
    }

    static func double(_ key: String, in args: [String: JSONValue]) -> Double? {
        args[key]?.doubleValue
    }

    static func uuid(_ key: String, in args: [String: JSONValue]) -> UUID? {
        args[key]?.stringValue.flatMap(UUID.init(uuidString:))
    }

    static func stringArray(_ key: String, in args: [String: JSONValue]) -> [String]? {
        guard let items = args[key]?.arrayValue else { return nil }
        var result: [String] = []
        for item in items {
            guard let text = item.stringValue else { return nil }
            result.append(text)
        }
        return result
    }
}
