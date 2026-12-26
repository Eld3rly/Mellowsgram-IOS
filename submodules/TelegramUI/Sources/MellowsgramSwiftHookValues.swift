import Foundation
import TelegramCore
import MellowsgramPlugins

private typealias HookValue = MellowsgramPluginNativeValue
private typealias HookScope = MellowsgramPluginSwiftObjectScope

// Peer ids are decimal strings, so JavaScript never rounds a 64-bit id.
extension EnginePeer.Id: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        .string(String(self.toInt64()))
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EnginePeer.Id? {
        guard case let .string(string) = value, let raw = Int64(string), String(raw) == string, raw >= 0 else { return nil }
        // PeerId's initializer asserts on noncanonical encodings. Validate the
        // packed id range before constructing it, including the legacy max id.
        let bits = UInt64(raw)
        guard (bits >> 59 == 0 && bits != 0x0000_0007_0000_0000) || bits == 0x7fff_ffff_0000_0000 else { return nil }
        let peer = EnginePeer.Id(raw)
        return peer.toInt64() == raw ? peer : nil
    }
}

extension EngineMessage.Id: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        .dictionary([
            "$type": .string("MessageId"),
            "peerId": self.peerId.pluginValue(in: scope),
            "namespace": self.namespace.pluginValue,
            "id": self.id.pluginValue
        ])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EngineMessage.Id? {
        guard case let .dictionary(fields) = value, fields.count == 4,
              fields["$type"] == .string("MessageId"),
              let peerValue = fields["peerId"], let peer = EnginePeer.Id.fromPluginValue(peerValue, in: scope),
              let namespaceValue = fields["namespace"], let namespace = Int32.fromPluginValue(namespaceValue),
              let idValue = fields["id"], let id = Int32.fromPluginValue(idValue) else { return nil }
        return EngineMessage.Id(peerId: peer, namespace: namespace, id: id)
    }
}

extension EngineMessage.Index: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        .dictionary([
            "$type": .string("MessageIndex"),
            "id": self.id.pluginValue(in: scope),
            "timestamp": self.timestamp.pluginValue
        ])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EngineMessage.Index? {
        guard case let .dictionary(fields) = value, fields.count == 3,
              fields["$type"] == .string("MessageIndex"),
              let idValue = fields["id"], let id = EngineMessage.Id.fromPluginValue(idValue, in: scope),
              let timestampValue = fields["timestamp"], let timestamp = Int32.fromPluginValue(timestampValue) else { return nil }
        return EngineMessage.Index(id: id, timestamp: timestamp)
    }
}

private func messageFields(_ message: EngineMessage, scope: HookScope) -> [String: HookValue] {
    [
        "id": message.id.pluginValue(in: scope),
        "text": .string(message.text),
        "timestamp": message.timestamp.pluginValue,
        "stableId": message.stableId.pluginValue,
        "authorId": message.author.map { $0.id.pluginValue(in: scope) } ?? .null
    ]
}

extension TelegramCore.EngineMessage: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        scope.store(self, type: "EngineMessage", fields: messageFields(self, scope: scope))
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EngineMessage? {
        guard let (original, fields) = scope.resolve(value, type: "EngineMessage", editable: ["text"], as: EngineMessage.self),
              case let .string(text)? = fields["text"] else { return nil }
        return original.withUpdatedText(text)
    }
}

extension TelegramCore.EnginePeer: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        var fields: [String: HookValue] = ["id": self.id.pluginValue(in: scope)]
        switch self {
        case let .user(user):
            fields["kind"] = .string("user")
            fields["firstName"] = user.firstName.pluginValue
            fields["lastName"] = user.lastName.pluginValue
        case .legacyGroup: fields["kind"] = .string("legacyGroup")
        case .channel: fields["kind"] = .string("channel")
        case .community: fields["kind"] = .string("community")
        case .secretChat: fields["kind"] = .string("secretChat")
        }
        return scope.store(self, type: "EnginePeer", fields: fields)
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EnginePeer? {
        // Only user peers expose editable names. Try the immutable form for
        // other peer kinds so their original native representation is retained.
        if let (original, fields) = scope.resolve(value, type: "EnginePeer", editable: ["firstName", "lastName"], as: EnginePeer.self),
           case let .user(user) = original,
           let firstValue = fields["firstName"], let firstName = (String?).fromPluginValue(firstValue),
           let lastValue = fields["lastName"], let lastName = (String?).fromPluginValue(lastValue) {
            if firstName == user.firstName && lastName == user.lastName { return original }
            return .user(user.withUpdatedNames(firstName: firstName, lastName: lastName))
        }
        return scope.resolve(value, type: "EnginePeer", editable: [], as: EnginePeer.self)?.0
    }
}
