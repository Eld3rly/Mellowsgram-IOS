import Foundation

public struct PeerId: Hashable {
    private let raw: Int64
    public init(_ raw: Int64) { self.raw = raw }
    public func toInt64() -> Int64 { raw }
}
public struct MessageId: Hashable {
    public let peerId: PeerId
    public let namespace: Int32
    public let id: Int32
    public init(peerId: PeerId, namespace: Int32, id: Int32) {
        self.peerId = peerId; self.namespace = namespace; self.id = id
    }
}
public struct MessageIndex: Equatable {
    public let id: MessageId
    public let timestamp: Int32
    public init(id: MessageId, timestamp: Int32) { self.id = id; self.timestamp = timestamp }
}
public struct FixtureFlags: Equatable {
    public var rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
}
public struct FixtureBits: Equatable {
    public var rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
}
public struct FixtureValue: Codable, Equatable {
    public var title: String
    public var count: Int64
    public init(title: String = "", count: Int64 = 0) { self.title = title; self.count = count }
}
public protocol Peer { var id: PeerId { get } }
public struct TelegramPeerUsername {
    public let flags: FixtureFlags
    public let username: String
    public init(flags: FixtureFlags, username: String) { self.flags = flags; self.username = username }
}
public final class TelegramUser: Peer {
    public let id: PeerId
    public let accessHash: Int64?
    public let firstName: String?
    public let lastName: String?
    public let username: String?
    public let phone: String?
    public let photo: [FixtureValue]
    public let botInfo: FixtureValue?
    public let restrictionInfo: FixtureValue?
    public let flags: FixtureFlags
    public let emojiStatus: FixtureValue?
    public let usernames: [TelegramPeerUsername]
    public let storiesHidden: Bool?
    public let nameColor: FixtureValue?
    public let backgroundEmojiId: Int64?
    public let profileColor: FixtureValue?
    public let profileBackgroundEmojiId: Int64?
    public let subscriberCount: Int32?
    public let verificationIconFileId: Int64?
    public let linkedCommunityId: PeerId?
    public init(id: PeerId, accessHash: Int64? = nil, firstName: String? = nil, lastName: String? = nil, username: String? = nil, phone: String? = nil, photo: [FixtureValue] = [], botInfo: FixtureValue? = nil, restrictionInfo: FixtureValue? = nil, flags: FixtureFlags = .init(rawValue: 0), emojiStatus: FixtureValue? = nil, usernames: [TelegramPeerUsername] = [], storiesHidden: Bool? = nil, nameColor: FixtureValue? = nil, backgroundEmojiId: Int64? = nil, profileColor: FixtureValue? = nil, profileBackgroundEmojiId: Int64? = nil, subscriberCount: Int32? = nil, verificationIconFileId: Int64? = nil, linkedCommunityId: PeerId? = nil) {
        self.id = id
        self.accessHash = accessHash
        self.firstName = firstName
        self.lastName = lastName
        self.username = username
        self.phone = phone
        self.photo = photo
        self.botInfo = botInfo
        self.restrictionInfo = restrictionInfo
        self.flags = flags
        self.emojiStatus = emojiStatus
        self.usernames = usernames
        self.storiesHidden = storiesHidden
        self.nameColor = nameColor
        self.backgroundEmojiId = backgroundEmojiId
        self.profileColor = profileColor
        self.profileBackgroundEmojiId = profileBackgroundEmojiId
        self.subscriberCount = subscriberCount
        self.verificationIconFileId = verificationIconFileId
        self.linkedCommunityId = linkedCommunityId
    }
}
public final class TelegramGroup: Peer {
    public let id: PeerId
    public let title: String
    public let photo: [FixtureValue]
    public let participantCount: Int
    public let role: FixtureValue
    public let membership: FixtureValue
    public let flags: FixtureFlags
    public let defaultBannedRights: FixtureValue?
    public let migrationReference: FixtureValue?
    public let creationDate: Int32
    public let version: Int32
    public init(id: PeerId, title: String = "", photo: [FixtureValue] = [], participantCount: Int = 0, role: FixtureValue = .init(), membership: FixtureValue = .init(), flags: FixtureFlags = .init(rawValue: 0), defaultBannedRights: FixtureValue? = nil, migrationReference: FixtureValue? = nil, creationDate: Int32 = 0, version: Int32 = 0) {
        self.id = id
        self.title = title
        self.photo = photo
        self.participantCount = participantCount
        self.role = role
        self.membership = membership
        self.flags = flags
        self.defaultBannedRights = defaultBannedRights
        self.migrationReference = migrationReference
        self.creationDate = creationDate
        self.version = version
    }
}
public final class TelegramChannel: Peer {
    public let id: PeerId
    public let accessHash: Int64?
    public let title: String
    public let username: String?
    public let photo: [FixtureValue]
    public let creationDate: Int32
    public let version: Int32
    public let participationStatus: FixtureValue
    public let info: FixtureValue
    public let flags: FixtureFlags
    public let restrictionInfo: FixtureValue?
    public let adminRights: FixtureValue?
    public let bannedRights: FixtureValue?
    public let defaultBannedRights: FixtureValue?
    public let usernames: [TelegramPeerUsername]
    public let storiesHidden: Bool?
    public let nameColor: FixtureValue?
    public let backgroundEmojiId: Int64?
    public let profileColor: FixtureValue?
    public let profileBackgroundEmojiId: Int64?
    public let emojiStatus: FixtureValue?
    public let approximateBoostLevel: Int32?
    public let subscriptionUntilDate: Int32?
    public let verificationIconFileId: Int64?
    public let sendPaidMessageStars: FixtureValue?
    public let linkedMonoforumId: PeerId?
    public let linkedCommunityId: PeerId?
    public init(id: PeerId, accessHash: Int64? = nil, title: String = "", username: String? = nil, photo: [FixtureValue] = [], creationDate: Int32 = 0, version: Int32 = 0, participationStatus: FixtureValue = .init(), info: FixtureValue = .init(), flags: FixtureFlags = .init(rawValue: 0), restrictionInfo: FixtureValue? = nil, adminRights: FixtureValue? = nil, bannedRights: FixtureValue? = nil, defaultBannedRights: FixtureValue? = nil, usernames: [TelegramPeerUsername] = [], storiesHidden: Bool? = nil, nameColor: FixtureValue? = nil, backgroundEmojiId: Int64? = nil, profileColor: FixtureValue? = nil, profileBackgroundEmojiId: Int64? = nil, emojiStatus: FixtureValue? = nil, approximateBoostLevel: Int32? = nil, subscriptionUntilDate: Int32? = nil, verificationIconFileId: Int64? = nil, sendPaidMessageStars: FixtureValue? = nil, linkedMonoforumId: PeerId? = nil, linkedCommunityId: PeerId? = nil) {
        self.id = id
        self.accessHash = accessHash
        self.title = title
        self.username = username
        self.photo = photo
        self.creationDate = creationDate
        self.version = version
        self.participationStatus = participationStatus
        self.info = info
        self.flags = flags
        self.restrictionInfo = restrictionInfo
        self.adminRights = adminRights
        self.bannedRights = bannedRights
        self.defaultBannedRights = defaultBannedRights
        self.usernames = usernames
        self.storiesHidden = storiesHidden
        self.nameColor = nameColor
        self.backgroundEmojiId = backgroundEmojiId
        self.profileColor = profileColor
        self.profileBackgroundEmojiId = profileBackgroundEmojiId
        self.emojiStatus = emojiStatus
        self.approximateBoostLevel = approximateBoostLevel
        self.subscriptionUntilDate = subscriptionUntilDate
        self.verificationIconFileId = verificationIconFileId
        self.sendPaidMessageStars = sendPaidMessageStars
        self.linkedMonoforumId = linkedMonoforumId
        self.linkedCommunityId = linkedCommunityId
    }
}
public final class TelegramCommunity: Peer {
    public let id: PeerId
    public let accessHash: Int64?
    public let title: String
    public let photo: [FixtureValue]
    public let creationDate: Int32
    public let participationStatus: FixtureValue
    public let flags: FixtureFlags
    public let collapsedInDialogs: Bool?
    public let adminRights: FixtureValue?
    public let defaultBannedRights: FixtureValue?
    public init(id: PeerId, accessHash: Int64? = nil, title: String = "", photo: [FixtureValue] = [], creationDate: Int32 = 0, participationStatus: FixtureValue = .init(), flags: FixtureFlags = .init(rawValue: 0), collapsedInDialogs: Bool? = nil, adminRights: FixtureValue? = nil, defaultBannedRights: FixtureValue? = nil) {
        self.id = id
        self.accessHash = accessHash
        self.title = title
        self.photo = photo
        self.creationDate = creationDate
        self.participationStatus = participationStatus
        self.flags = flags
        self.collapsedInDialogs = collapsedInDialogs
        self.adminRights = adminRights
        self.defaultBannedRights = defaultBannedRights
    }
}
public final class TelegramSecretChat: Peer {
    public let id: PeerId
    public let creationDate: Int32
    public let regularPeerId: PeerId
    public let accessHash: Int64
    public let role: FixtureValue
    public let embeddedState: FixtureValue
    public let messageAutoremoveTimeout: Int32?
    public init(id: PeerId, creationDate: Int32 = 0, regularPeerId: PeerId = .init(0), accessHash: Int64 = 0, role: FixtureValue = .init(), embeddedState: FixtureValue = .init(), messageAutoremoveTimeout: Int32? = nil) {
        self.id = id
        self.creationDate = creationDate
        self.regularPeerId = regularPeerId
        self.accessHash = accessHash
        self.role = role
        self.embeddedState = embeddedState
        self.messageAutoremoveTimeout = messageAutoremoveTimeout
    }
}

public enum EnginePeer {
    public typealias Id = PeerId
    case user(TelegramUser), legacyGroup(TelegramGroup), channel(TelegramChannel), community(TelegramCommunity), secretChat(TelegramSecretChat)
    public init(_ peer: any Peer) {
        switch peer {
        case let p as TelegramUser: self = .user(p)
        case let p as TelegramGroup: self = .legacyGroup(p)
        case let p as TelegramChannel: self = .channel(p)
        case let p as TelegramCommunity: self = .community(p)
        case let p as TelegramSecretChat: self = .secretChat(p)
        default: fatalError()
        }
    }
    public func _asPeer() -> any Peer {
        switch self {
        case let .user(p): return p
        case let .legacyGroup(p): return p
        case let .channel(p): return p
        case let .community(p): return p
        case let .secretChat(p): return p
        }
    }
    public var id: Id { _asPeer().id }
}
public protocol FixtureAttribute {}
public final class ViewCountMessageAttribute: FixtureAttribute {
    public let count: Int
    public init(count: Int) { self.count = count }
}
public final class EditedMessageAttribute: FixtureAttribute {
    public let date: Int32; public let isHidden: Bool
    public init(date: Int32, isHidden: Bool) { self.date = date; self.isHidden = isHidden }
}
public final class AuthorSignatureMessageAttribute: FixtureAttribute {
    public let signature: String
    public init(signature: String) { self.signature = signature }
}
public final class EffectMessageAttribute: FixtureAttribute {
    public let id: Int64
    public init(id: Int64) { self.id = id }
}
public final class ConsumableContentMessageAttribute: FixtureAttribute {
    public let consumed: Bool
    public init(consumed: Bool) { self.consumed = consumed }
}
public final class AutoremoveTimeoutMessageAttribute: FixtureAttribute {
    public let timeout: Int32
    public let countdownBeginTime: Int32?
    public init(timeout: Int32, countdownBeginTime: Int32?) {
        self.timeout = timeout
        self.countdownBeginTime = countdownBeginTime
    }
}
public final class BoostCountMessageAttribute: FixtureAttribute {
    public let count: Int
    public init(count: Int) {
        self.count = count
    }
}
public final class ConsumablePersonalMentionMessageAttribute: FixtureAttribute {
    public let consumed: Bool
    public let pending: Bool
    public init(consumed: Bool, pending: Bool) {
        self.consumed = consumed
        self.pending = pending
    }
}
public final class DeferredCloudIdMessageAttribute: FixtureAttribute {
    public let id: Int32
    public let pts: Int32?
    public init(id: Int32, pts: Int32?) {
        self.id = id
        self.pts = pts
    }
}
public final class EmojiSearchQueryMessageAttribute: FixtureAttribute {
    public let query: String
    public init(query: String) {
        self.query = query
    }
}
public final class ForwardCountMessageAttribute: FixtureAttribute {
    public let count: Int
    public init(count: Int) {
        self.count = count
    }
}
public final class ForwardHideSendersNamesMessageAttribute: FixtureAttribute {
    public let hideNames: Bool
    public let hideCaptions: Bool
    public init(hideNames: Bool, hideCaptions: Bool) {
        self.hideNames = hideNames
        self.hideCaptions = hideCaptions
    }
}
public final class InlineBotMessageAttribute: FixtureAttribute {
    public let peerId: PeerId?
    public let title: String?
    public init(peerId: PeerId?, title: String?) {
        self.peerId = peerId
        self.title = title
    }
}
public final class InlineBusinessBotMessageAttribute: FixtureAttribute {
    public let peerId: PeerId?
    public let title: String?
    public init(peerId: PeerId?, title: String?) {
        self.peerId = peerId
        self.title = title
    }
}
public final class OutgoingScheduleInfoMessageAttribute: FixtureAttribute {
    public let scheduleTime: Int32
    public let repeatPeriod: Int32?
    public init(scheduleTime: Int32, repeatPeriod: Int32?) {
        self.scheduleTime = scheduleTime
        self.repeatPeriod = repeatPeriod
    }
}
public final class SendAsMessageAttribute: FixtureAttribute {
    public let peerId: PeerId
    public init(peerId: PeerId) {
        self.peerId = peerId
    }
}
public final class SourceReferenceMessageAttribute: FixtureAttribute {
    public let messageId: MessageId
    public init(messageId: MessageId) {
        self.messageId = messageId
    }
}
public final class ReplyMessageAttribute: FixtureAttribute {
    public let messageId: MessageId
    public let threadMessageId: MessageId?
    public let quote: FixtureValue?
    public let isQuote: Bool
    public let innerSubject: FixtureValue?
    public init(messageId: MessageId, threadMessageId: MessageId?, quote: FixtureValue?, isQuote: Bool, innerSubject: FixtureValue?) {
        self.messageId = messageId
        self.threadMessageId = threadMessageId
        self.quote = quote
        self.isQuote = isQuote
        self.innerSubject = innerSubject
    }
}
public final class ReplyThreadMessageAttribute: FixtureAttribute {
    public let count: Int32
    public let latestUsers: [PeerId]
    public let commentsPeerId: PeerId?
    public let maxMessageId: Int32?
    public let maxReadMessageId: Int32?
    public init(count: Int32, latestUsers: [PeerId], commentsPeerId: PeerId?, maxMessageId: Int32?, maxReadMessageId: Int32?) {
        self.count = count
        self.latestUsers = latestUsers
        self.commentsPeerId = commentsPeerId
        self.maxMessageId = maxMessageId
        self.maxReadMessageId = maxReadMessageId
    }
}
public final class TextEntitiesMessageAttribute: FixtureAttribute {
    public let entities: [FixtureValue]
    public init(entities: [FixtureValue]) {
        self.entities = entities
    }
}
public final class WasScheduledMessageAttribute: FixtureAttribute {
    public let approximateCompletionTime: Int32
    public init(approximateCompletionTime: Int32) {
        self.approximateCompletionTime = approximateCompletionTime
    }
}
public final class OutgoingChatContextResultMessageAttribute: FixtureAttribute {
    public let queryId: Int64
    public let id: String
    public let hideVia: Bool
    public let webpageUrl: String?
    public init(queryId: Int64, id: String, hideVia: Bool, webpageUrl: String?) {
        self.queryId = queryId
        self.id = id
        self.hideVia = hideVia
        self.webpageUrl = webpageUrl
    }
}

public final class TelegramMediaContact {
    public let firstName: String; public let lastName: String; public let phoneNumber: String
    public let peerId: PeerId?; public let vCardData: String?
    public init(firstName: String, lastName: String, phoneNumber: String, peerId: PeerId?, vCardData: String?) {
        self.firstName = firstName; self.lastName = lastName; self.phoneNumber = phoneNumber
        self.peerId = peerId; self.vCardData = vCardData
    }
}
public final class TelegramMediaDice {
    public let emoji: String; public let tonAmount: Int64?; public let value: Int32?; public let gameOutcome: FixtureValue?
    public init(emoji: String, tonAmount: Int64?, value: Int32?, gameOutcome: FixtureValue?) {
        self.emoji = emoji; self.tonAmount = tonAmount; self.value = value; self.gameOutcome = gameOutcome
    }
}
public final class TelegramMediaMap {
    public let latitude: Double; public let longitude: Double; public let heading: Int32?; public let accuracyRadius: Double?
    public let venue: FixtureValue?; public let address: FixtureValue?
    public let liveBroadcastingTimeout: Int32?; public let liveProximityNotificationRadius: Int32?
    public init(latitude: Double, longitude: Double, heading: Int32?, accuracyRadius: Double?, venue: FixtureValue?,
                address: FixtureValue?, liveBroadcastingTimeout: Int32?, liveProximityNotificationRadius: Int32?) {
        self.latitude = latitude; self.longitude = longitude; self.heading = heading; self.accuracyRadius = accuracyRadius
        self.venue = venue; self.address = address; self.liveBroadcastingTimeout = liveBroadcastingTimeout
        self.liveProximityNotificationRadius = liveProximityNotificationRadius
    }
}
public final class TelegramMediaFile {
    public let fileId: FixtureValue; public let partialReference: FixtureValue?; public let resource: FixtureValue
    public let previewRepresentations: [FixtureValue]; public let videoThumbnails: [FixtureValue]
    public let videoCover: FixtureValue?; public let immediateThumbnailData: Data?
    public let mimeType: String; public let size: Int64?; public let attributes: [FixtureValue]
    public let alternativeRepresentations: [TelegramMediaFile]
    public init(fileId: FixtureValue, partialReference: FixtureValue?, resource: FixtureValue,
                previewRepresentations: [FixtureValue], videoThumbnails: [FixtureValue], videoCover: FixtureValue?,
                immediateThumbnailData: Data?, mimeType: String, size: Int64?, attributes: [FixtureValue],
                alternativeRepresentations: [TelegramMediaFile]) {
        self.fileId = fileId; self.partialReference = partialReference; self.resource = resource
        self.previewRepresentations = previewRepresentations; self.videoThumbnails = videoThumbnails
        self.videoCover = videoCover; self.immediateThumbnailData = immediateThumbnailData; self.mimeType = mimeType
        self.size = size; self.attributes = attributes; self.alternativeRepresentations = alternativeRepresentations
    }
}
public struct EngineMessageReplyQuote {
    public var text: String; public var offset: Int?; public var entities: [FixtureValue]
    public var media: FixtureValue?; public var richText: [FixtureValue]?
    public init(text: String, offset: Int?, entities: [FixtureValue], media: FixtureValue?, richText: [FixtureValue]?) {
        self.text = text; self.offset = offset; self.entities = entities; self.media = media; self.richText = richText
    }
}
public enum UserPresenceStatus {
    case none, present(until: Int32), recently(isHidden: Bool), lastWeek(isHidden: Bool), lastMonth(isHidden: Bool)
}
public final class TelegramUserPresence {
    public let status: UserPresenceStatus; public let lastActivity: Int32
    public init(status: UserPresenceStatus, lastActivity: Int32) { self.status = status; self.lastActivity = lastActivity }
}
public extension EnginePeer {
    struct Presence {
        public enum Status {
            case present(until: Int32), recently(isHidden: Bool), lastWeek(isHidden: Bool), lastMonth(isHidden: Bool), longTimeAgo
        }
        public var status: Status; public var lastActivity: Int32
        public init(status: Status, lastActivity: Int32) { self.status = status; self.lastActivity = lastActivity }
    }
}
public final class EngineRenderedPeer {
    public let peerId: PeerId; public let peers: [PeerId: EnginePeer]; public let associatedMedia: [String: String]
    public init(peerId: PeerId, peers: [PeerId: EnginePeer], associatedMedia: [String: String]) {
        self.peerId = peerId; self.peers = peers; self.associatedMedia = associatedMedia
    }
}
public enum TelegramMediaExpiredContentData: Int32 { case image, file, voiceMessage, videoMessage }
public final class TelegramMediaImage {
    public let imageId: FixtureValue
    public let representations: [FixtureValue]
    public let videoRepresentations: [FixtureValue]
    public let immediateThumbnailData: Data?
    public let emojiMarkup: FixtureValue?
    public let reference: FixtureValue?
    public let partialReference: FixtureValue?
    public let flags: FixtureFlags
    public let video: TelegramMediaFile?
    public init(imageId: FixtureValue, representations: [FixtureValue], videoRepresentations: [FixtureValue], immediateThumbnailData: Data?, emojiMarkup: FixtureValue?, reference: FixtureValue?, partialReference: FixtureValue?, flags: FixtureFlags, video: TelegramMediaFile?) {
        self.imageId = imageId
        self.representations = representations
        self.videoRepresentations = videoRepresentations
        self.immediateThumbnailData = immediateThumbnailData
        self.emojiMarkup = emojiMarkup
        self.reference = reference
        self.partialReference = partialReference
        self.flags = flags
        self.video = video
    }
}
public final class TelegramMediaAction {
    public let action: FixtureValue
    public init(action: FixtureValue) {
        self.action = action
    }
}
public final class TelegramMediaExpiredContent {
    public let data: TelegramMediaExpiredContentData
    public init(data: TelegramMediaExpiredContentData) {
        self.data = data
    }
}
public final class TelegramMediaGame {
    public let gameId: Int64
    public let accessHash: Int64
    public let name: String
    public let title: String
    public let description: String
    public let image: TelegramMediaImage?
    public let file: TelegramMediaFile?
    public init(gameId: Int64, accessHash: Int64, name: String, title: String, description: String, image: TelegramMediaImage?, file: TelegramMediaFile?) {
        self.gameId = gameId
        self.accessHash = accessHash
        self.name = name
        self.title = title
        self.description = description
        self.image = image
        self.file = file
    }
}
public final class TelegramMediaInvoice {
    public let title: String
    public let description: String
    public let photo: TelegramMediaWebFile?
    public let receiptMessageId: MessageId?
    public let currency: String
    public let totalAmount: Int64
    public let startParam: String
    public let extendedMedia: [FixtureValue]
    public let subscriptionPeriod: Int32?
    public let flags: FixtureFlags
    public let version: Int32
    public init(title: String, description: String, photo: TelegramMediaWebFile?, receiptMessageId: MessageId?, currency: String, totalAmount: Int64, startParam: String, extendedMedia: [FixtureValue], subscriptionPeriod: Int32?, flags: FixtureFlags, version: Int32) {
        self.title = title
        self.description = description
        self.photo = photo
        self.receiptMessageId = receiptMessageId
        self.currency = currency
        self.totalAmount = totalAmount
        self.startParam = startParam
        self.extendedMedia = extendedMedia
        self.subscriptionPeriod = subscriptionPeriod
        self.flags = flags
        self.version = version
    }
}
public final class TelegramMediaPoll {
    public let pollId: FixtureValue
    public let publicity: FixtureValue
    public let kind: FixtureValue
    public let text: String
    public let textEntities: [FixtureValue]
    public let options: [FixtureValue]
    public let correctAnswers: [Data]?
    public let results: FixtureValue
    public let isClosed: Bool
    public let deadlineTimeout: Int32?
    public let deadlineDate: Int32?
    public let pollHash: Int64
    public let openAnswers: Bool
    public let revotingDisabled: Bool
    public let shuffleAnswers: Bool
    public let hideResultsUntilClose: Bool
    public let isCreator: Bool
    public let attachedMedia: FixtureValue?
    public let restrictToSubscribers: Bool
    public let countries: [String]
    public init(pollId: FixtureValue, publicity: FixtureValue, kind: FixtureValue, text: String, textEntities: [FixtureValue], options: [FixtureValue], correctAnswers: [Data]?, results: FixtureValue, isClosed: Bool, deadlineTimeout: Int32?, deadlineDate: Int32?, pollHash: Int64, openAnswers: Bool, revotingDisabled: Bool, shuffleAnswers: Bool, hideResultsUntilClose: Bool, isCreator: Bool, attachedMedia: FixtureValue?, restrictToSubscribers: Bool, countries: [String]) {
        self.pollId = pollId
        self.publicity = publicity
        self.kind = kind
        self.text = text
        self.textEntities = textEntities
        self.options = options
        self.correctAnswers = correctAnswers
        self.results = results
        self.isClosed = isClosed
        self.deadlineTimeout = deadlineTimeout
        self.deadlineDate = deadlineDate
        self.pollHash = pollHash
        self.openAnswers = openAnswers
        self.revotingDisabled = revotingDisabled
        self.shuffleAnswers = shuffleAnswers
        self.hideResultsUntilClose = hideResultsUntilClose
        self.isCreator = isCreator
        self.attachedMedia = attachedMedia
        self.restrictToSubscribers = restrictToSubscribers
        self.countries = countries
    }
}
public final class TelegramMediaWebFile {
    public let resource: FixtureValue
    public let mimeType: String
    public let size: Int32
    public let attributes: [FixtureValue]
    public init(resource: FixtureValue, mimeType: String, size: Int32, attributes: [FixtureValue]) {
        self.resource = resource
        self.mimeType = mimeType
        self.size = size
        self.attributes = attributes
    }
}
public final class TelegramMediaWebpage {
    public let webpageId: FixtureValue
    public let content: FixtureValue
    public init(webpageId: FixtureValue, content: FixtureValue) {
        self.webpageId = webpageId
        self.content = content
    }
}
public final class TelegramMediaStory {
    public let storyId: FixtureValue
    public let isMention: Bool
    public init(storyId: FixtureValue, isMention: Bool) {
        self.storyId = storyId
        self.isMention = isMention
    }
}
public final class TelegramMediaGiveaway {
    public let flags: FixtureFlags
    public let channelPeerIds: [PeerId]
    public let countries: [String]
    public let quantity: Int32
    public let prize: FixtureValue
    public let untilDate: Int32
    public let prizeDescription: String?
    public init(flags: FixtureFlags, channelPeerIds: [PeerId], countries: [String], quantity: Int32, prize: FixtureValue, untilDate: Int32, prizeDescription: String?) {
        self.flags = flags
        self.channelPeerIds = channelPeerIds
        self.countries = countries
        self.quantity = quantity
        self.prize = prize
        self.untilDate = untilDate
        self.prizeDescription = prizeDescription
    }
}
public final class TelegramMediaGiveawayResults {
    public let flags: FixtureFlags
    public let launchMessageId: MessageId
    public let additionalChannelsCount: Int32
    public let winnersPeerIds: [PeerId]
    public let winnersCount: Int32
    public let unclaimedCount: Int32
    public let prize: FixtureValue
    public let untilDate: Int32
    public let prizeDescription: String?
    public init(flags: FixtureFlags, launchMessageId: MessageId, additionalChannelsCount: Int32, winnersPeerIds: [PeerId], winnersCount: Int32, unclaimedCount: Int32, prize: FixtureValue, untilDate: Int32, prizeDescription: String?) {
        self.flags = flags
        self.launchMessageId = launchMessageId
        self.additionalChannelsCount = additionalChannelsCount
        self.winnersPeerIds = winnersPeerIds
        self.winnersCount = winnersCount
        self.unclaimedCount = unclaimedCount
        self.prize = prize
        self.untilDate = untilDate
        self.prizeDescription = prizeDescription
    }
}
public final class TelegramMediaPaidContent {
    public let amount: Int64
    public let extendedMedia: [FixtureValue]
    public init(amount: Int64, extendedMedia: [FixtureValue]) {
        self.amount = amount
        self.extendedMedia = extendedMedia
    }
}
public final class TelegramMediaTodo {
    public let flags: FixtureFlags
    public let text: String
    public let textEntities: [FixtureValue]
    public let items: [FixtureValue]
    public let completions: [FixtureValue]
    public init(flags: FixtureFlags, text: String, textEntities: [FixtureValue], items: [FixtureValue], completions: [FixtureValue]) {
        self.flags = flags
        self.text = text
        self.textEntities = textEntities
        self.items = items
        self.completions = completions
    }
}
public final class TelegramMediaLiveStream {
    public let call: FixtureValue
    public let kind: FixtureValue
    public init(call: FixtureValue, kind: FixtureValue) {
        self.call = call
        self.kind = kind
    }
}
public final class TelegramMediaWidget {
    public let width: Int32
    public let height: Int32
    public let payload: Data
    public let isCopy: Bool
    public let canQuery: Bool
    public let backgroundQuery: Bool
    public let chatData: Data?
    public let publicData: Data?
    public let publicDataHash: Int64?
    public let widgetId: Int64?
    public let invertMedia: Bool
    public init(width: Int32, height: Int32, payload: Data, isCopy: Bool, canQuery: Bool, backgroundQuery: Bool, chatData: Data?, publicData: Data?, publicDataHash: Int64?, widgetId: Int64?, invertMedia: Bool) {
        self.width = width
        self.height = height
        self.payload = payload
        self.isCopy = isCopy
        self.canQuery = canQuery
        self.backgroundQuery = backgroundQuery
        self.chatData = chatData
        self.publicData = publicData
        self.publicDataHash = publicDataHash
        self.widgetId = widgetId
        self.invertMedia = invertMedia
    }
}
public enum EngineMedia {
    case image(TelegramMediaImage)
    case file(TelegramMediaFile)
    case geo(TelegramMediaMap)
    case contact(TelegramMediaContact)
    case action(TelegramMediaAction)
    case dice(TelegramMediaDice)
    case expiredContent(TelegramMediaExpiredContent)
    case game(TelegramMediaGame)
    case invoice(TelegramMediaInvoice)
    case poll(TelegramMediaPoll)
    case unsupported(FixtureValue)
    case webFile(TelegramMediaWebFile)
    case webpage(TelegramMediaWebpage)
    case story(TelegramMediaStory)
    case giveaway(TelegramMediaGiveaway)
    case giveawayResults(TelegramMediaGiveawayResults)
    case paidContent(TelegramMediaPaidContent)
    case todo(TelegramMediaTodo)
    case liveStream(TelegramMediaLiveStream)
    case widget(TelegramMediaWidget)
    case custom(FixtureValue)
}
public final class EngineMessage {
    public typealias Id = MessageId
    public typealias Index = MessageIndex
    public typealias Attribute = any FixtureAttribute
    public typealias Flags = FixtureBits
    public typealias Tags = FixtureBits
    public typealias GlobalTags = FixtureBits
    public typealias LocalTags = FixtureBits
    public typealias CustomTag = Data
    public struct GroupInfo {
        public let stableId: UInt32
        public init(stableId: UInt32) { self.stableId = stableId }
    }
    public final class AssociatedThreadInfo {
        public let title: String; public let icon: Int64?; public let iconColor: Int32; public let isClosed: Bool
        public init(title: String, icon: Int64?, iconColor: Int32, isClosed: Bool) {
            self.title = title; self.icon = icon; self.iconColor = iconColor; self.isClosed = isClosed
        }
    }
    public struct ForwardInfo {
        public typealias Flags = FixtureFlags
        public let author: (any Peer)?; public let source: (any Peer)?; public let sourceMessageId: Id?
        public let date: Int32; public let authorSignature: String?; public let psaType: String?; public let flags: Flags
        public init(author: (any Peer)?, source: (any Peer)?, sourceMessageId: Id?, date: Int32,
                    authorSignature: String?, psaType: String?, flags: Flags) {
            self.author = author; self.source = source; self.sourceMessageId = sourceMessageId; self.date = date
            self.authorSignature = authorSignature; self.psaType = psaType; self.flags = flags
        }
    }
    public let id: Id; public let text: String; public let timestamp: Int32; public let stableId: UInt32
    public let stableVersion: UInt32; public let globallyUniqueId: Int64?; public let groupingKey: Int64?
    public let groupInfo: GroupInfo?; public let threadId: Int64?
    public let flags: Flags; public let tags: Tags; public let globalTags: GlobalTags; public let localTags: LocalTags
    public let customTags: [CustomTag]; public let forwardInfo: ForwardInfo?; public let author: EnginePeer?
    public let attributes: [Attribute]; public let engineMedia: [EngineMedia]; public let enginePeers: [PeerId: EnginePeer]
    public let associatedMessages: [Id: EngineMessage]; public let associatedMessageIds: [Id]
    public let associatedMedia: [String: String]; public let associatedStories: [String: String]
    public let associatedThreadInfo: AssociatedThreadInfo?; public let richText: FixtureValue? = nil
    public init(stableId: UInt32, stableVersion: UInt32, id: Id, globallyUniqueId: Int64?, groupingKey: Int64?,
                groupInfo: GroupInfo?, threadId: Int64?, timestamp: Int32, flags: Flags, tags: Tags,
                globalTags: GlobalTags, localTags: LocalTags, customTags: [CustomTag], forwardInfo: ForwardInfo?,
                author: EnginePeer?, text: String, attributes: [Attribute], media: [EngineMedia], peers: [PeerId: EnginePeer],
                associatedMessages: [Id: EngineMessage], associatedMessageIds: [Id], associatedMedia: [String: String],
                associatedThreadInfo: AssociatedThreadInfo?, associatedStories: [String: String]) {
        self.stableId = stableId; self.stableVersion = stableVersion; self.id = id; self.globallyUniqueId = globallyUniqueId
        self.groupingKey = groupingKey; self.groupInfo = groupInfo; self.threadId = threadId; self.timestamp = timestamp
        self.flags = flags; self.tags = tags; self.globalTags = globalTags; self.localTags = localTags; self.customTags = customTags
        self.forwardInfo = forwardInfo; self.author = author; self.text = text; self.attributes = attributes
        self.engineMedia = media; self.enginePeers = peers; self.associatedMessages = associatedMessages
        self.associatedMessageIds = associatedMessageIds; self.associatedMedia = associatedMedia
        self.associatedThreadInfo = associatedThreadInfo; self.associatedStories = associatedStories
    }
    public convenience init(id: Id, text: String, timestamp: Int32, stableId: UInt32, author: EnginePeer?) {
        self.init(stableId: stableId, stableVersion: 0, id: id, globallyUniqueId: nil, groupingKey: nil, groupInfo: nil,
                  threadId: nil, timestamp: timestamp, flags: .init(rawValue: 0), tags: .init(rawValue: 0),
                  globalTags: .init(rawValue: 0), localTags: .init(rawValue: 0), customTags: [], forwardInfo: nil,
                  author: author, text: text, attributes: [], media: [], peers: [:], associatedMessages: [:],
                  associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:])
    }
    public convenience init(_ original: EngineMessage) {
        self.init(stableId: original.stableId, stableVersion: original.stableVersion, id: original.id,
                  globallyUniqueId: original.globallyUniqueId, groupingKey: original.groupingKey, groupInfo: original.groupInfo,
                  threadId: original.threadId, timestamp: original.timestamp, flags: original.flags, tags: original.tags,
                  globalTags: original.globalTags, localTags: original.localTags, customTags: original.customTags,
                  forwardInfo: original.forwardInfo, author: original.author, text: original.text, attributes: original.attributes,
                  media: original.engineMedia, peers: original.enginePeers, associatedMessages: original.associatedMessages,
                  associatedMessageIds: original.associatedMessageIds, associatedMedia: original.associatedMedia,
                  associatedThreadInfo: original.associatedThreadInfo, associatedStories: original.associatedStories)
    }
}
