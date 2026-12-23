/// An immutable snapshot delivered after the Postbox transaction commits.
/// Plugins never receive a mutable Postbox message or run on its queue.
public struct MellowsgramPluginMessageEvent {
    public enum Kind: String {
        case added
        case edited
        case deleted
    }

    public let kind: Kind
    public let messageId: MessageId
    public let authorId: PeerId?
    public let text: String
    public let previousText: String?
    public let timestamp: Int32
    public let incoming: Bool
    public let source: String

    public init(
        kind: Kind,
        messageId: MessageId,
        authorId: PeerId?,
        text: String,
        previousText: String? = nil,
        timestamp: Int32,
        incoming: Bool,
        source: String
    ) {
        self.kind = kind
        self.messageId = messageId
        self.authorId = authorId
        self.text = text
        self.previousText = previousText
        self.timestamp = timestamp
        self.incoming = incoming
        self.source = source
    }
}
