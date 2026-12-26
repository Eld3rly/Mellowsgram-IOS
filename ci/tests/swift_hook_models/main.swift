import Foundation
import TelegramCore
import MellowsgramPlugins

func edited(_ value: MellowsgramPluginNativeValue, key: String, replacement: MellowsgramPluginNativeValue) -> MellowsgramPluginNativeValue {
    guard case var .dictionary(fields) = value else { fatalError("Expected snapshot") }
    fields[key] = replacement
    return .dictionary(fields)
}

let scope = MellowsgramPluginSwiftObjectScope()
let noPresence = UserPresenceStatus.none
if case .none? = UserPresenceStatus.fromPluginValue(noPresence.pluginValue(in: scope), in: scope) {
} else { fatalError("Expected a present enum value for the none status") }
let presence = TelegramUserPresence(status: .present(until: 123), lastActivity: 42)
let presenceCopy = TelegramUserPresence.fromPluginValue(presence.pluginValue(in: scope), in: scope)
precondition(presenceCopy?.lastActivity == 42)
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
precondition(EngineMessage.fromPluginValue(edited(changed, key: "timestamp", replacement: .number(1)), in: scope)?.timestamp == 1)
precondition(EngineMessage.fromPluginValue(edited(changed, key: "id", replacement: .null), in: scope) == nil)
let authorSnapshot = peer.pluginValue(in: scope)
let updatedAuthor = edited(authorSnapshot, key: "username", replacement: .string("newname"))
let updatedMessage = EngineMessage.fromPluginValue(edited(changed, key: "author", replacement: updatedAuthor), in: scope)
if case let .user(updatedUser)? = updatedMessage?.author {
    precondition(updatedUser.username == "newname")
} else { fatalError("Expected updated author") }
let channel = EnginePeer.channel(TelegramChannel(id: PeerId(456), title: "Old"))
let updatedChannel = EnginePeer.fromPluginValue(edited(channel.pluginValue(in: scope), key: "title", replacement: .string("New")), in: scope)
if case let .channel(value)? = updatedChannel {
    precondition(value.title == "New" && value.id == PeerId(456))
} else { fatalError("Expected channel") }
let contact = EngineMedia.contact(TelegramMediaContact(firstName: "A", lastName: "B", phoneNumber: "123", peerId: nil, vCardData: nil))
let updatedContact = EngineMedia.fromPluginValue(edited(contact.pluginValue(in: scope), key: "phoneNumber", replacement: .string("456")), in: scope)
if case let .contact(value)? = updatedContact { precondition(value.phoneNumber == "456") }
else { fatalError("Expected contact") }
let widget = EngineMedia.widget(TelegramMediaWidget(width: 20, height: 30, payload: Data([1, 2]),
    isCopy: false, canQuery: false, backgroundQuery: false, chatData: nil, publicData: nil,
    publicDataHash: nil, widgetId: nil, invertMedia: false))
let changedWidget = EngineMedia.fromPluginValue(edited(widget.pluginValue(in: scope), key: "width", replacement: .number(40)), in: scope)
if case let .widget(value)? = changedWidget {
    precondition(value.width == 40 && value.height == 30 && value.payload == Data([1, 2]))
} else { fatalError("Expected widget") }
let expired = EngineMedia.expiredContent(TelegramMediaExpiredContent(data: .image))
let changedExpired = EngineMedia.fromPluginValue(edited(expired.pluginValue(in: scope), key: "data", replacement: .number(1)), in: scope)
if case let .expiredContent(value)? = changedExpired { precondition(value.data == .file) }
else { fatalError("Expected expired content") }
let attribute = ViewCountMessageAttribute(count: 2)
let withAttribute = EngineMessage(stableId: 1, stableVersion: 0, id: id, globallyUniqueId: nil, groupingKey: nil,
    groupInfo: nil, threadId: nil, timestamp: 100, flags: .init(rawValue: 0), tags: .init(rawValue: 0),
    globalTags: .init(rawValue: 0), localTags: .init(rawValue: 0), customTags: [], forwardInfo: nil,
    author: peer, text: "Old", attributes: [attribute], media: [contact], peers: [peerId: peer],
    associatedMessages: [:], associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:])
guard case let .dictionary(messageFields) = withAttribute.pluginValue(in: scope),
      case let .array(attributes)? = messageFields["attributes"] else { fatalError("Expected attributes") }
let changedAttributes: MellowsgramPluginNativeValue = .array([edited(attributes[0], key: "count", replacement: .number(10))])
let changedAttributeMessage = EngineMessage.fromPluginValue(edited(.dictionary(messageFields), key: "attributes", replacement: changedAttributes), in: scope)
precondition((changedAttributeMessage?.attributes.first as? ViewCountMessageAttribute)?.count == 10)
scope.close()
precondition(EngineMessage.fromPluginValue(changed, in: scope) == nil)
