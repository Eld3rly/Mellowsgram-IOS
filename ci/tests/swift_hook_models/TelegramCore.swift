// Minimal public API surface for testing the production hook adapters on Linux.
public struct PeerId: Equatable {
    private let raw: Int64
    public init(_ raw: Int64) { self.raw = raw }
    public func toInt64() -> Int64 { raw }
}

public struct MessageId: Equatable {
    public let peerId: PeerId
    public let namespace: Int32
    public let id: Int32
    public init(peerId: PeerId, namespace: Int32, id: Int32) {
        self.peerId = peerId
        self.namespace = namespace
        self.id = id
    }
}

public struct MessageIndex: Equatable {
    public let id: MessageId
    public let timestamp: Int32
    public init(id: MessageId, timestamp: Int32) {
        self.id = id
        self.timestamp = timestamp
    }
}

public final class TelegramUser {
    public let id: PeerId
    public let firstName: String?
    public let lastName: String?
    public init(id: PeerId, firstName: String?, lastName: String?) {
        self.id = id
        self.firstName = firstName
        self.lastName = lastName
    }
    public func withUpdatedNames(firstName: String?, lastName: String?) -> TelegramUser {
        TelegramUser(id: id, firstName: firstName, lastName: lastName)
    }
}

public enum EnginePeer {
    public typealias Id = PeerId
    case user(TelegramUser)
    case legacyGroup(PeerId)
    case channel(PeerId)
    case community(PeerId)
    case secretChat(PeerId)
    public var id: Id {
        switch self {
        case let .user(user): return user.id
        case let .legacyGroup(id), let .channel(id), let .community(id), let .secretChat(id): return id
        }
    }
}

public final class EngineMessage {
    public typealias Id = MessageId
    public typealias Index = MessageIndex
    public let id: Id
    public let text: String
    public let timestamp: Int32
    public let stableId: UInt32
    public let author: EnginePeer?
    public init(id: Id, text: String, timestamp: Int32, stableId: UInt32, author: EnginePeer?) {
        self.id = id
        self.text = text
        self.timestamp = timestamp
        self.stableId = stableId
        self.author = author
    }
    public func withUpdatedText(_ text: String) -> EngineMessage? {
        EngineMessage(id: id, text: text, timestamp: timestamp, stableId: stableId, author: author)
    }
}
