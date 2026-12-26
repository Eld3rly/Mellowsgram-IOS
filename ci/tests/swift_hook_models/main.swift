import Foundation
import TelegramCore
import MellowsgramPlugins

func edited(_ value: MellowsgramPluginNativeValue, key: String, replacement: MellowsgramPluginNativeValue) -> MellowsgramPluginNativeValue {
    guard case var .dictionary(fields) = value else { fatalError("Expected snapshot") }
    fields[key] = replacement
    return .dictionary(fields)
}

let scope = MellowsgramPluginSwiftObjectScope()
let peerId = PeerId(123)
let id = MessageId(peerId: peerId, namespace: 0, id: 42)
let index = MessageIndex(id: id, timestamp: 100)
precondition(PeerId.fromPluginValue(peerId.pluginValue(in: scope), in: scope) == peerId)
precondition(PeerId.fromPluginValue(.string("3000000000000000000"), in: scope) == nil)
precondition(PeerId.fromPluginValue(.string("300.0"), in: scope) == nil)
precondition(MessageId.fromPluginValue(id.pluginValue(in: scope), in: scope) == id)
precondition(MessageIndex.fromPluginValue(index.pluginValue(in: scope), in: scope) == index)

let user = TelegramUser(id: peerId, firstName: "Old", lastName: nil)
let peer = EnginePeer.user(user)
let peerValue = peer.pluginValue(in: scope)
let newPeer = EnginePeer.fromPluginValue(edited(peerValue, key: "firstName", replacement: .string("New")), in: scope)
if case let .user(newUser)? = newPeer {
    precondition(newUser.firstName == "New" && newUser.id == peerId)
} else {
    fatalError("Expected user")
}

let message = EngineMessage(id: id, text: "Old", timestamp: 100, stableId: 1, author: peer)
let snapshot = message.pluginValue(in: scope)
let changed = edited(snapshot, key: "text", replacement: .string("New"))
let decoded = EngineMessage.fromPluginValue(changed, in: scope)
precondition(decoded?.text == "New" && decoded?.id == id && decoded?.timestamp == 100)
precondition(EngineMessage.fromPluginValue(edited(changed, key: "timestamp", replacement: .number(1)), in: scope) == nil)
scope.close()
precondition(EngineMessage.fromPluginValue(changed, in: scope) == nil)
