import Foundation
import CoreFoundation
import JavaScriptCore
import ObjectiveC

public enum MellowsgramPluginNativeValue: Equatable {
    case null
    case boolean(Bool)
    case number(Double)
    case string(String)
    case bytes(Data)
    case array([MellowsgramPluginNativeValue])
    case dictionary([String: MellowsgramPluginNativeValue])
    case handle(String)
}

public enum MellowsgramPluginNativeError: LocalizedError {
    case unsupportedValue
    case invalidHandle
    case unsupportedSelector
    case unsupportedArguments
    case recursionLimit

    public var errorDescription: String? {
        switch self {
        case .unsupportedValue: return "The value is not supported by the Mellowsgram native bridge."
        case .invalidHandle: return "The native object handle is invalid or expired."
        case .unsupportedSelector: return "The native selector is not exposed by the Mellowsgram broker."
        case .unsupportedArguments: return "Raw pointers, variadic calls, and unsupported structures are not available to plugins."
        case .recursionLimit: return "The hook recursion guard rejected a recursive invocation."
        }
    }
}

public enum MellowsgramPluginValueCodec {
    public static func decode(_ value: JSValue) throws -> MellowsgramPluginNativeValue {
        if value.isNull || value.isUndefined { return .null }
        guard let object = value.toObject() else { return .null }
        return try self.decode(object, depth: 0)
    }

    public static func decode(_ value: Any, depth: Int = 0) throws -> MellowsgramPluginNativeValue {
        guard depth <= 24 else { throw MellowsgramPluginNativeError.unsupportedValue }
        if value is NSNull { return .null }
        if let value = value as? NSNumber {
            if CFGetTypeID(value) == CFBooleanGetTypeID() { return .boolean(value.boolValue) }
            let number = value.doubleValue
            guard number.isFinite else { throw MellowsgramPluginNativeError.unsupportedValue }
            return .number(number)
        }
        if let value = value as? String {
            guard value.count <= 16_384 else { throw MellowsgramPluginNativeError.unsupportedValue }
            return .string(value)
        }
        if let value = value as? Data {
            guard value.count <= 64 * 1024 else { throw MellowsgramPluginNativeError.unsupportedValue }
            return .bytes(value)
        }
        if let value = value as? [Any] {
            guard value.count <= 256 else { throw MellowsgramPluginNativeError.unsupportedValue }
            return .array(try value.map { try self.decode($0, depth: depth + 1) })
        }
        if let value = value as? [AnyHashable: Any] {
            if value.count == 1, let encoded = value["$bytes"] as? String {
                guard encoded.utf8.count <= 87_384, let data = Data(base64Encoded: encoded),
                      data.count <= 64 * 1024 else { throw MellowsgramPluginNativeError.unsupportedValue }
                return .bytes(data)
            }
            guard value.count <= 256 else { throw MellowsgramPluginNativeError.unsupportedValue }
            var result: [String: MellowsgramPluginNativeValue] = [:]
            for (key, item) in value {
                guard let key = key as? String, key.count <= 256 else { throw MellowsgramPluginNativeError.unsupportedValue }
                result[key] = try self.decode(item, depth: depth + 1)
            }
            if result.count == 1, let encoded = result["$bytes"], case let .string(base64) = encoded, let data = Data(base64Encoded: base64) {
                return .bytes(data)
            }
            if result.count == 1, let encoded = result["$handle"], case let .string(handle) = encoded, !handle.isEmpty {
                return .handle(handle)
            }
            return .dictionary(result)
        }
        throw MellowsgramPluginNativeError.unsupportedValue
    }

    public static func object(_ value: MellowsgramPluginNativeValue) -> Any {
        switch value {
        case .null: return NSNull()
        case let .boolean(value): return value
        case let .number(value): return value
        case let .string(value): return value
        case let .bytes(value): return ["$bytes": value.base64EncodedString()]
        case let .array(value): return value.map(self.object)
        case let .dictionary(value): return value.mapValues(self.object)
        case let .handle(value): return ["$handle": value]
        }
    }

    public static func jsValue(_ value: MellowsgramPluginNativeValue, context: JSContext) -> JSValue {
        return JSValue(object: self.object(value), in: context)
    }
}

/// Stable UI hook names. These operate on local presentation values only.
public enum MellowsgramPluginUIHook: String, CaseIterable {
    case historyProject = "history.project"
    case messageRender = "message.render"
    case messageStatus = "message.status"
    case messageActions = "message.actions"
    case chatLifecycle = "chat.lifecycle"
    case mediaResolve = "media.resolve"

    public var selector: String { self.rawValue.replacingOccurrences(of: ".", with: "_") }
    public static let className = "Mellowsgram.UI"

    static func from(selector: String) -> Self? {
        return self.allCases.first { $0.selector == selector }
    }
}

public enum MellowsgramPluginHookPhase: String, Codable {
    case before
    case after
    case replace
}

public struct MellowsgramPluginHookContext {
    public let className: String
    public let selector: String
    public let arguments: [MellowsgramPluginNativeValue]
    public let result: MellowsgramPluginNativeValue?

    public init(className: String, selector: String, arguments: [MellowsgramPluginNativeValue], result: MellowsgramPluginNativeValue?) {
        self.className = className
        self.selector = selector
        self.arguments = arguments
        self.result = result
    }
}

public enum MellowsgramPluginHookDecision {
    case unchanged
    case arguments([MellowsgramPluginNativeValue])
    case result(MellowsgramPluginNativeValue)
}

public final class MellowsgramPluginHookRegistry {
    public typealias Handler = (MellowsgramPluginHookContext) -> MellowsgramPluginHookDecision

    fileprivate struct Hook {
        let token: String
        let pluginId: String
        let className: String
        let selector: String
        let phase: MellowsgramPluginHookPhase
        let sequence: UInt64
        let handler: Handler
    }

    public static let shared = MellowsgramPluginHookRegistry()
    private let lock = NSLock()
    private var hooks: [String: Hook] = [:]
    private var nextSequence: UInt64 = 0
    private var swiftHooksEnabled = UserDefaults.standard.bool(forKey: "MellowsgramExperimentalSwiftHooks")

    public var experimentalSwiftHooksEnabled: Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.swiftHooksEnabled
    }

    public func setExperimentalSwiftHooksEnabled(_ enabled: Bool) {
        self.lock.lock()
        self.swiftHooksEnabled = enabled
        self.lock.unlock()
        UserDefaults.standard.set(enabled, forKey: "MellowsgramExperimentalSwiftHooks")
    }

    public func hasHooks(className: String, selector: String) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        if className.hasPrefix("TelegramUI.") && !self.swiftHooksEnabled { return false }
        return self.hooks.values.contains { $0.className == className && $0.selector == selector }
    }

    public struct Invocation {
        public let arguments: [MellowsgramPluginNativeValue]
        public let replacement: MellowsgramPluginNativeValue?
        fileprivate let hooks: [Hook]
        fileprivate let className: String
        fileprivate let selector: String
    }

    private func run(_ hook: Hook, arguments: [MellowsgramPluginNativeValue], result: MellowsgramPluginNativeValue?) -> MellowsgramPluginHookDecision {
        let key = "mellowsgram.hook.callback.\(hook.className).\(hook.selector)"
        let dictionary = Thread.current.threadDictionary
        guard dictionary[key] == nil else { return .unchanged }
        dictionary[key] = true
        defer { dictionary.removeObject(forKey: key) }
        return hook.handler(MellowsgramPluginHookContext(className: hook.className, selector: hook.selector, arguments: arguments, result: result))
    }

    /// Split phases let generated async and throwing methods retain their
    /// original Swift effects without passing an escaping closure across them.
    public func begin(className: String, selector: String, arguments: [MellowsgramPluginNativeValue]) -> Invocation {
        self.lock.lock()
        let matching = (className.hasPrefix("TelegramUI.") && !self.swiftHooksEnabled) ? [] : self.hooks.values.filter {
            $0.className == className && $0.selector == selector
        }.sorted {
            if $0.pluginId != $1.pluginId { return $0.pluginId < $1.pluginId }
            return $0.sequence < $1.sequence
        }
        self.lock.unlock()
        var current = arguments
        var replacement: MellowsgramPluginNativeValue?
        for hook in matching where hook.phase != .after {
            switch self.run(hook, arguments: current, result: nil) {
            case .unchanged: break
            case let .arguments(args): current = args
            case let .result(value):
                if hook.phase == .replace { replacement = value }
            }
            if replacement != nil { break }
        }
        return Invocation(arguments: current, replacement: replacement, hooks: matching, className: className, selector: selector)
    }

    public func finish(_ invocation: Invocation, result: MellowsgramPluginNativeValue, arguments: [MellowsgramPluginNativeValue]? = nil) -> MellowsgramPluginNativeValue {
        var current = result
        for hook in invocation.hooks where hook.phase == .after {
            if case let .result(value) = self.run(hook, arguments: arguments ?? invocation.arguments, result: current) {
                current = value
            }
        }
        return current
    }

    @discardableResult
    public func register(pluginId: String, className: String, selector: String, phase: MellowsgramPluginHookPhase, handler: @escaping Handler) -> String {
        let token = UUID().uuidString
        self.lock.lock()
        self.nextSequence &+= 1
        self.hooks[token] = Hook(token: token, pluginId: pluginId, className: className, selector: selector, phase: phase, sequence: self.nextSequence, handler: handler)
        self.lock.unlock()
        return token
    }

    public func remove(_ token: String) {
        self.lock.lock()
        self.hooks.removeValue(forKey: token)
        self.lock.unlock()
    }

    public func removeAll(pluginId: String) {
        self.lock.lock()
        self.hooks = self.hooks.filter { $0.value.pluginId != pluginId }
        self.lock.unlock()
    }

    public func invoke(className: String, selector: String, arguments: [MellowsgramPluginNativeValue], original: ([MellowsgramPluginNativeValue]) -> MellowsgramPluginNativeValue?) -> MellowsgramPluginNativeValue? {
        guard self.hasHooks(className: className, selector: selector) else { return original(arguments) }
        let recursionKey = "mellowsgram.hook.\(className).\(selector)"
        let dictionary = Thread.current.threadDictionary
        if dictionary[recursionKey] != nil { return original(arguments) }

        self.lock.lock()
        let matching = self.hooks.values.filter { $0.className == className && $0.selector == selector }.sorted {
            if $0.pluginId != $1.pluginId { return $0.pluginId < $1.pluginId }
            return $0.sequence < $1.sequence
        }
        self.lock.unlock()
        if matching.isEmpty { return original(arguments) }
        dictionary[recursionKey] = true
        defer { dictionary.removeObject(forKey: recursionKey) }

        var currentArguments = arguments
        var replaceResult: MellowsgramPluginNativeValue?
        for hook in matching where hook.phase == .before || hook.phase == .replace {
            let decision = hook.handler(MellowsgramPluginHookContext(className: className, selector: selector, arguments: currentArguments, result: nil))
            switch decision {
            case .unchanged:
                break
            case let .arguments(arguments):
                currentArguments = arguments
                break
            case let .result(result):
                if hook.phase == .replace { replaceResult = result }
            }
            if replaceResult != nil { break }
        }

        var result = replaceResult ?? original(currentArguments)
        for hook in matching where hook.phase == .after {
            switch hook.handler(MellowsgramPluginHookContext(className: className, selector: selector, arguments: currentArguments, result: result)) {
            case .unchanged, .arguments:
                break
            case let .result(replacement):
                result = replacement
            }
        }
        return result
    }
}

/// Swift-only adapters call this registry at explicit, stable hook points.
/// It avoids pretending that pure Swift has Objective-C's universal runtime
/// reflection while still exposing the same before/after/replace semantics.
public enum MellowsgramHookRegistry {
    private static let lock = NSLock()
    private static var compositeTokens: [String: [String]] = [:]

    @discardableResult
    public static func register(_ key: String, arguments: @escaping ([MellowsgramPluginNativeValue]) -> [MellowsgramPluginNativeValue], result: @escaping (MellowsgramPluginNativeValue?) -> MellowsgramPluginNativeValue?) -> String {
        let parts = key.split(separator: ".", maxSplits: 1).map(String.init)
        let className = parts.first ?? key
        let selector = parts.count > 1 ? parts[1] : "invoke"
        let before = MellowsgramPluginHookRegistry.shared.register(pluginId: "__swift__", className: className, selector: selector, phase: .before) { context in
            return .arguments(arguments(context.arguments))
        }
        let after = MellowsgramPluginHookRegistry.shared.register(pluginId: "__swift__", className: className, selector: selector, phase: .after) { context in
            return result(context.result).map(MellowsgramPluginHookDecision.result) ?? .unchanged
        }
        let composite = UUID().uuidString
        self.lock.lock()
        self.compositeTokens[composite] = [before, after]
        self.lock.unlock()
        return composite
    }

    public static func remove(_ token: String) {
        self.lock.lock()
        let tokens = self.compositeTokens.removeValue(forKey: token) ?? [token]
        self.lock.unlock()
        for token in tokens { MellowsgramPluginHookRegistry.shared.remove(token) }
    }
}

public final class MellowsgramPluginNativeBroker {
    private struct NativeObject {
        let pluginId: String?
        let object: AnyObject
        let className: String
        let methods: [String: ([MellowsgramPluginNativeValue]) throws -> MellowsgramPluginNativeValue]
    }

    private let lock = NSLock()
    private var objects: [String: NativeObject] = [:]

    public init() {}

    public func classes() -> [String] {
        let count = objc_getClassList(nil, 0)
        var result = Set<String>()
        if count > 0 {
            let classes = UnsafeMutablePointer<AnyClass>.allocate(capacity: Int(count))
            defer { classes.deallocate() }
            _ = objc_getClassList(AutoreleasingUnsafeMutablePointer<AnyClass>(classes), count)
            for index in 0 ..< Int(count) {
                let cls: AnyClass = classes[index]
                result.insert(String(cString: class_getName(cls)))
            }
        }
        self.lock.lock()
        result.formUnion(self.objects.values.map(\.className))
        self.lock.unlock()
        return result.sorted()
    }

    public func describe(_ className: String, selector: String? = nil) -> [[String: String]] {
        guard let cls = NSClassFromString(className) else { return [] }
        var result: [[String: String]] = []
        var count: UInt32 = 0
        if let methods = class_copyMethodList(cls, &count) {
            defer { free(methods) }
            for index in 0 ..< Int(count) {
                let method = methods[index]
                let name = NSStringFromSelector(method_getName(method))
                if selector == nil || selector == name {
                    result.append(["selector": name, "typeEncoding": method_getTypeEncoding(method).map { String(cString: $0) } ?? ""])
                }
            }
        }
        return result.sorted { ($0["selector"] ?? "") < ($1["selector"] ?? "") }
    }

    public func register(object: AnyObject, className: String, methods: [String: ([MellowsgramPluginNativeValue]) throws -> MellowsgramPluginNativeValue]) -> String {
        return self.register(pluginId: nil, object: object, className: className, methods: methods)
    }

    public func register(pluginId: String?, object: AnyObject, className: String, methods: [String: ([MellowsgramPluginNativeValue]) throws -> MellowsgramPluginNativeValue]) -> String {
        let handle = UUID().uuidString
        self.lock.lock()
        self.objects[handle] = NativeObject(pluginId: pluginId, object: object, className: className, methods: methods)
        self.lock.unlock()
        return handle
    }

    public func release(handle: String) {
        self.lock.lock()
        self.objects.removeValue(forKey: handle)
        self.lock.unlock()
    }

    public func release(handle: String, pluginId: String) {
        self.lock.lock()
        if self.objects[handle]?.pluginId == pluginId { self.objects.removeValue(forKey: handle) }
        self.lock.unlock()
    }

    public func registerScoped(pluginId: String, object: AnyObject, className: String, methods: [String: ([MellowsgramPluginNativeValue]) throws -> MellowsgramPluginNativeValue]) throws -> String {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.objects.values.filter({ $0.pluginId == pluginId }).count < 64 else {
            throw MellowsgramPluginNativeError.invalidHandle
        }
        let handle = UUID().uuidString
        self.objects[handle] = NativeObject(pluginId: pluginId, object: object, className: className, methods: methods)
        return handle
    }

    public func releaseAll(pluginId: String) {
        self.lock.lock()
        self.objects = self.objects.filter { $0.value.pluginId != pluginId }
        self.lock.unlock()
    }

    public func call(handle: String, selector: String, arguments: [MellowsgramPluginNativeValue]) throws -> MellowsgramPluginNativeValue {
        return try self.call(handle: handle, pluginId: nil, selector: selector, arguments: arguments)
    }

    public func call(handle: String, pluginId: String?, selector: String, arguments: [MellowsgramPluginNativeValue]) throws -> MellowsgramPluginNativeValue {
        self.lock.lock()
        let object = self.objects[handle]
        self.lock.unlock()
        guard let object else { throw MellowsgramPluginNativeError.invalidHandle }
        guard object.pluginId == nil || object.pluginId == pluginId else { throw MellowsgramPluginNativeError.invalidHandle }
        guard let method = object.methods[selector] else { throw MellowsgramPluginNativeError.unsupportedSelector }
        guard arguments.count <= 16 else { throw MellowsgramPluginNativeError.unsupportedArguments }
        return try method(arguments)
    }
}

public struct MellowsgramPluginProvidedObject {
    public let className: String
    public let object: AnyObject
    public let methods: [String: ([MellowsgramPluginNativeValue]) throws -> MellowsgramPluginNativeValue]

    public init(className: String, object: AnyObject, methods: [String: ([MellowsgramPluginNativeValue]) throws -> MellowsgramPluginNativeValue]) {
        self.className = className
        self.object = object
        self.methods = methods
    }
}

public struct MellowsgramPluginUIField: Codable, Equatable {
    public let type: String
    public let id: String
    public let title: String
    public let placeholder: String?
    public let min: Double?
    public let max: Double?
    public let step: Double?
}

public struct MellowsgramPluginUIRequest: Codable, Equatable {
    public let id: String
    public let pluginId: String
    public let kind: String
    public let title: String
    public let message: String?
    public let placeholder: String?
    public let fields: [MellowsgramPluginUIField]?
}
