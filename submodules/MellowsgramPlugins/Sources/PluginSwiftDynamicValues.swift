import Foundation
import CoreFoundation

// The dynamic path covers concrete Swift types that do not have a dedicated
// adapter. Codable values are editable JSON projections. Other values remain
// opaque, invocation-scoped references and can be passed back unchanged.
public enum MellowsgramPluginSwiftDynamic {
    private static let maximumItems = 256
    private static let maximumJSONBytes = 64 * 1024

    public static func encode<T>(_ value: T, in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        if let value = value as? any MellowsgramPluginSwiftBridgeValue {
            return value.pluginValue(in: scope)
        }
        if let value = value as? any PluginSwiftDynamicContainer {
            return value.pluginDynamicValue(in: scope)
        }
        let name = String(reflecting: T.self)
        let type = "Swift:" + name
        if !(T.self is AnyObject.Type), T.self is any Decodable.Type, let value = value as? any Encodable,
           let data = try? JSONEncoder().encode(value), data.count <= maximumJSONBytes,
           let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
           let projection = try? self.fromJSON(json, depth: 0) {
            return scope.store(value, type: type, fields: ["value": projection, "encoding": .string("json")])
        }
        return scope.store(value, type: type, fields: ["encoding": .string("opaque")])
    }

    public static func decode<T>(_ type: T.Type, from value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> T? {
        if let type = type as? any MellowsgramPluginSwiftBridgeValue.Type {
            return type.fromPluginValue(value, in: scope) as? T
        }
        if let type = type as? any PluginSwiftDynamicContainer.Type {
            return type.fromPluginDynamicValue(value, in: scope) as? T
        }
        let name = "Swift:" + String(reflecting: T.self)
        if let (original, _) = scope.resolve(value, type: name, editable: [], as: T.self) {
            return original
        }
        guard let (original, fields) = scope.resolve(value, type: name, editable: ["value"], as: T.self),
              let projection = fields["value"], fields["encoding"] == .string("json") else { return nil }
        // Keep class identity when the plugin returned the unmodified snapshot.
        if let originalSnapshot = scope.originalFields(value, type: name), originalSnapshot["value"] == projection {
            return original
        }
        guard let decodable = T.self as? any Decodable.Type,
              let json = try? self.toJSON(projection, depth: 0),
              let data = try? JSONSerialization.data(withJSONObject: json, options: [.fragmentsAllowed]),
              data.count <= maximumJSONBytes,
              let decoded = try? JSONDecoder().decode(decodable, from: data) else { return nil }
        return decoded as? T
    }

    private static func fromJSON(_ json: Any, depth: Int) throws -> MellowsgramPluginNativeValue {
        guard depth <= 8 else { throw MellowsgramPluginNativeError.unsupportedValue }
        if json is NSNull { return .null }
        if let number = json as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .boolean(number.boolValue) }
            let double = number.doubleValue
            guard double.isFinite else { throw MellowsgramPluginNativeError.unsupportedValue }
            let representation = String(cString: number.objCType)
            if ["q", "Q", "l", "L"].contains(representation), abs(double) > 9_007_199_254_740_991 {
                return .dictionary(["$integer": .string(number.stringValue)])
            }
            return .number(double)
        }
        if let string = json as? String {
            guard string.count <= 16_384 else { throw MellowsgramPluginNativeError.unsupportedValue }
            return .string(string)
        }
        if let array = json as? [Any] {
            guard array.count <= maximumItems else { throw MellowsgramPluginNativeError.unsupportedValue }
            return .array(try array.map { try self.fromJSON($0, depth: depth + 1) })
        }
        if let dictionary = json as? [String: Any] {
            guard dictionary.count <= maximumItems, dictionary.keys.allSatisfy({ $0.count <= 256 }) else {
                throw MellowsgramPluginNativeError.unsupportedValue
            }
            return .dictionary(try dictionary.mapValues { try self.fromJSON($0, depth: depth + 1) })
        }
        throw MellowsgramPluginNativeError.unsupportedValue
    }

    private static func toJSON(_ value: MellowsgramPluginNativeValue, depth: Int) throws -> Any {
        guard depth <= 8 else { throw MellowsgramPluginNativeError.unsupportedValue }
        switch value {
        case .null: return NSNull()
        case let .boolean(value): return value
        case let .number(value):
            guard value.isFinite else { throw MellowsgramPluginNativeError.unsupportedValue }
            return value
        case let .string(value):
            guard value.count <= 16_384 else { throw MellowsgramPluginNativeError.unsupportedValue }
            return value
        case let .array(value):
            guard value.count <= maximumItems else { throw MellowsgramPluginNativeError.unsupportedValue }
            return try value.map { try self.toJSON($0, depth: depth + 1) }
        case let .dictionary(value):
            guard value.count <= maximumItems else { throw MellowsgramPluginNativeError.unsupportedValue }
            if value.count == 1, case let .string(integer)? = value["$integer"] {
                if let signed = Int64(integer), String(signed) == integer { return NSNumber(value: signed) }
                if let unsigned = UInt64(integer), String(unsigned) == integer { return NSNumber(value: unsigned) }
                throw MellowsgramPluginNativeError.unsupportedValue
            }
            return try value.mapValues { try self.toJSON($0, depth: depth + 1) }
        default: throw MellowsgramPluginNativeError.unsupportedValue
        }
    }
}

private protocol PluginSwiftDynamicContainer {
    func pluginDynamicValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue
    static func fromPluginDynamicValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Any?
}

extension Optional: PluginSwiftDynamicContainer {
    fileprivate func pluginDynamicValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        switch self {
        case .none: return .null
        case let .some(value): return MellowsgramPluginSwiftDynamic.encode(value, in: scope)
        }
    }
    fileprivate static func fromPluginDynamicValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Any? {
        if case .null = value { return Optional<Wrapped>.none as Any }
        guard let decoded = MellowsgramPluginSwiftDynamic.decode(Wrapped.self, from: value, in: scope) else { return nil }
        return Optional<Wrapped>.some(decoded) as Any
    }
}

extension Array: PluginSwiftDynamicContainer {
    fileprivate func pluginDynamicValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        guard self.count <= 256 else { return scope.store(self, type: "Swift:" + String(reflecting: Self.self), fields: ["encoding": .string("opaque")]) }
        return .array(self.map { MellowsgramPluginSwiftDynamic.encode($0, in: scope) })
    }
    fileprivate static func fromPluginDynamicValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Any? {
        guard case let .array(items) = value, items.count <= 256 else {
            return scope.resolve(value, type: "Swift:" + String(reflecting: Self.self), editable: [], as: Self.self)?.0
        }
        var result: [Element] = []
        for item in items {
            guard let decoded = MellowsgramPluginSwiftDynamic.decode(Element.self, from: item, in: scope) else { return nil }
            result.append(decoded)
        }
        return result
    }
}

extension Dictionary: PluginSwiftDynamicContainer where Key == String {
    fileprivate func pluginDynamicValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        guard self.count <= 256 else { return scope.store(self, type: "Swift:" + String(reflecting: Self.self), fields: ["encoding": .string("opaque")]) }
        return .dictionary(self.mapValues { MellowsgramPluginSwiftDynamic.encode($0, in: scope) })
    }
    fileprivate static func fromPluginDynamicValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Any? {
        guard case let .dictionary(items) = value, items.count <= 256 else { return nil }
        if let (original, _) = scope.resolve(value, type: "Swift:" + String(reflecting: Self.self), editable: [], as: Self.self) { return original }
        var result: [String: Value] = [:]
        for (key, item) in items {
            guard let decoded = MellowsgramPluginSwiftDynamic.decode(Value.self, from: item, in: scope) else { return nil }
            result[key] = decoded
        }
        return result
    }
}
