import Foundation

/// Values which can cross a generated Swift hook without exposing memory or
/// relying on Swift ABI layout. A failed decode leaves the original value intact.
public protocol MellowsgramPluginSwiftBridgeValue {
    func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue
    static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Self?
}

public protocol MellowsgramPluginSwiftValue: MellowsgramPluginSwiftBridgeValue {
    var pluginValue: MellowsgramPluginNativeValue { get }
    static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> Self?
}

public extension MellowsgramPluginSwiftValue {
    func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue { self.pluginValue }
    static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Self? {
        self.fromPluginValue(value)
    }
}

/// References belong to one generated invocation. They never expose addresses,
/// and copies of a JS snapshot can only resolve while this scope is open.
public final class MellowsgramPluginSwiftObjectScope {
    private struct Entry {
        let value: Any
        let type: String
        let fields: [String: MellowsgramPluginNativeValue]
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var closed = false

    public init() {}

    public func close() {
        self.lock.lock()
        self.closed = true
        self.entries.removeAll()
        self.lock.unlock()
    }

    public func store<T>(_ value: T, type: String, fields: [String: MellowsgramPluginNativeValue]) -> MellowsgramPluginNativeValue {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard !self.closed, self.entries.count < 4096 else { return .dictionary(["$type": .string(type)]) }
        let ref = UUID().uuidString
        self.entries[ref] = Entry(value: value, type: type, fields: fields)
        var snapshot = fields
        snapshot["$type"] = .string(type)
        snapshot["$ref"] = .string(ref)
        return .dictionary(snapshot)
    }

    public func originalFields(_ value: MellowsgramPluginNativeValue, type: String) -> [String: MellowsgramPluginNativeValue]? {
        guard case let .dictionary(snapshot) = value, snapshot["$type"] == .string(type),
              case let .string(ref)? = snapshot["$ref"] else { return nil }
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let entry = self.entries[ref], entry.type == type else { return nil }
        return entry.fields
    }

    public func resolve<T>(_ value: MellowsgramPluginNativeValue, type: String, editable: Set<String>, as: T.Type) -> (T, [String: MellowsgramPluginNativeValue])? {
        guard case let .dictionary(snapshot) = value,
              snapshot["$type"] == .string(type),
              case let .string(ref)? = snapshot["$ref"] else { return nil }
        self.lock.lock()
        let entry = self.entries[ref]
        self.lock.unlock()
        guard let entry, entry.type == type, let original = entry.value as? T,
              snapshot.count == entry.fields.count + 2 else { return nil }
        for (key, field) in entry.fields where !editable.contains(key) {
            guard snapshot[key] == field else { return nil }
        }
        for key in editable where snapshot[key] == nil { return nil }
        return (original, snapshot)
    }
}

extension String: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { .string(self) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> String? {
        guard case let .string(result) = value else { return nil }
        return result
    }
}

extension Bool: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { .boolean(self) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> Bool? {
        guard case let .boolean(result) = value else { return nil }
        return result
    }
}

private func pluginIntegerValue<T: FixedWidthInteger>(_ value: T) -> MellowsgramPluginNativeValue {
    // JavaScript numbers cannot represent all 64-bit integers.
    if let number = Double(exactly: value), T(exactly: number) != nil, abs(number) <= 9_007_199_254_740_991 {
        return .number(number)
    }
    return .string(String(value))
}

private func pluginInteger<T: FixedWidthInteger>(_ value: MellowsgramPluginNativeValue, as: T.Type) -> T? {
    switch value {
    case let .number(number): return T(exactly: number)
    case let .string(string): return T(string)
    default: return nil
    }
}

extension Int: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { pluginIntegerValue(self) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> Int? { pluginInteger(value, as: Self.self) }
}
extension Int32: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { pluginIntegerValue(self) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> Int32? { pluginInteger(value, as: Self.self) }
}
extension Int64: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { pluginIntegerValue(self) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> Int64? { pluginInteger(value, as: Self.self) }
}
extension UInt: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { pluginIntegerValue(self) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> UInt? { pluginInteger(value, as: Self.self) }
}
extension UInt32: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { pluginIntegerValue(self) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> UInt32? { pluginInteger(value, as: Self.self) }
}
extension UInt64: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { pluginIntegerValue(self) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> UInt64? { pluginInteger(value, as: Self.self) }
}
extension Double: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { self.isFinite ? .number(self) : .null }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> Double? {
        guard case let .number(result) = value, result.isFinite else { return nil }
        return result
    }
}
extension Float: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { Double(self).pluginValue }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> Float? {
        guard let number = Double.fromPluginValue(value), abs(number) <= Double(Float.greatestFiniteMagnitude) else { return nil }
        return Float(number)
    }
}
extension Data: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { .bytes(self) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> Data? {
        guard case let .bytes(result) = value else { return nil }
        return result
    }
}
extension Optional: MellowsgramPluginSwiftBridgeValue where Wrapped: MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        self?.pluginValue(in: scope) ?? .null
    }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Wrapped?? {
        if case .null = value { return .some(nil) }
        guard let decoded = Wrapped.fromPluginValue(value, in: scope) else { return nil }
        return .some(decoded)
    }
}
extension Array: MellowsgramPluginSwiftBridgeValue where Element: MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        .array(self.map { $0.pluginValue(in: scope) })
    }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> [Element]? {
        guard case let .array(items) = value else { return nil }
        var result: [Element] = []
        for item in items {
            guard let decoded = Element.fromPluginValue(item, in: scope) else { return nil }
            result.append(decoded)
        }
        return result
    }
}
extension Dictionary: MellowsgramPluginSwiftBridgeValue where Key == String, Value: MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        .dictionary(self.mapValues { $0.pluginValue(in: scope) })
    }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> [String: Value]? {
        guard case let .dictionary(items) = value else { return nil }
        var result: [String: Value] = [:]
        for (key, item) in items {
            guard let decoded = Value.fromPluginValue(item, in: scope) else { return nil }
            result[key] = decoded
        }
        return result
    }
}

extension Optional: MellowsgramPluginSwiftValue where Wrapped: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { self?.pluginValue ?? .null }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> Wrapped?? {
        if case .null = value { return .some(nil) }
        guard let decoded = Wrapped.fromPluginValue(value) else { return nil }
        return .some(decoded)
    }
}
extension Array: MellowsgramPluginSwiftValue where Element: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { .array(self.map(\.pluginValue)) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> [Element]? {
        guard case let .array(items) = value else { return nil }
        var result: [Element] = []
        for item in items {
            guard let decoded = Element.fromPluginValue(item) else { return nil }
            result.append(decoded)
        }
        return result
    }
}
extension Dictionary: MellowsgramPluginSwiftValue where Key == String, Value: MellowsgramPluginSwiftValue {
    public var pluginValue: MellowsgramPluginNativeValue { .dictionary(self.mapValues(\.pluginValue)) }
    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue) -> [String: Value]? {
        guard case let .dictionary(items) = value else { return nil }
        var result: [String: Value] = [:]
        for (key, item) in items {
            guard let decoded = Value.fromPluginValue(item) else { return nil }
            result[key] = decoded
        }
        return result
    }
}

public struct MellowsgramPluginHookDescriptor {
    public let className: String
    public let selector: String
    public let arguments: [String]
    public let argumentLabels: [String]
    public let result: String
    public let mutableArguments: [Bool]
    public let canReplaceResult: Bool
    public let requiresMessageRead: Bool

    public init(className: String, selector: String, arguments: [String], argumentLabels: [String] = [], result: String, mutableArguments: [Bool] = [], canReplaceResult: Bool = true, requiresMessageRead: Bool = false) {
        self.className = className
        self.selector = selector
        self.arguments = arguments
        self.argumentLabels = argumentLabels
        self.result = result
        self.mutableArguments = mutableArguments
        self.canReplaceResult = canReplaceResult
        self.requiresMessageRead = requiresMessageRead
    }

    public var json: [String: Any] {
        ["className": self.className, "selector": self.selector, "arguments": self.arguments, "argumentLabels": self.argumentLabels, "result": self.result,
         "mutableArguments": self.mutableArguments, "canReplaceResult": self.canReplaceResult, "requiresMessageRead": self.requiresMessageRead]
    }
}

/// Called by generated, statically typed wrappers. Invalid replacements fall
/// back to the original typed result.
public enum MellowsgramPluginSwiftHooks {
    public static func invoke<T: MellowsgramPluginSwiftValue>(
        className: String, selector: String, arguments: [MellowsgramPluginNativeValue],
        original: ([MellowsgramPluginNativeValue]) -> T
    ) -> T {
        var originalResult: T?
        let result = MellowsgramPluginHookRegistry.shared.invoke(className: className, selector: selector, arguments: arguments) { args in
            let value = original(args)
            originalResult = value
            return value.pluginValue
        }
        if let result, let decoded = T.fromPluginValue(result) { return decoded }
        if let originalResult { return originalResult }
        return original(arguments)
    }

    public static func invokeVoid(
        className: String, selector: String, arguments: [MellowsgramPluginNativeValue],
        original: ([MellowsgramPluginNativeValue]) -> Void
    ) {
        _ = MellowsgramPluginHookRegistry.shared.invoke(className: className, selector: selector, arguments: arguments) { args in
            original(args)
            return .null
        }
    }
}
