import Foundation
import TelegramCore
import MellowsgramPlugins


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

private func pluginEncodeValue<T>(_ value: T, _ scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
    MellowsgramPluginSwiftDynamic.encode(value, in: scope)
}

private func read<T>(_ fields: [String: MellowsgramPluginNativeValue], _ key: String, like original: T, _ scope: MellowsgramPluginSwiftObjectScope) -> T? {
    guard let value = fields[key] else { return nil }
    return MellowsgramPluginSwiftDynamic.decode(T.self, from: value, in: scope)
}

extension EngineMessage.GroupInfo: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        .dictionary(["$type": .string("MessageGroupInfo"), "stableId": self.stableId.pluginValue])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Self? {
        guard case let .dictionary(fields) = value, fields.count == 2,
              fields["$type"] == .string("MessageGroupInfo"), let field = fields["stableId"],
              let stableId = UInt32.fromPluginValue(field) else { return nil }
        return Self(stableId: stableId)
    }
}

extension EngineMessage.AssociatedThreadInfo: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        .dictionary(["$type": .string("AssociatedThreadInfo"), "title": self.title.pluginValue,
                     "icon": self.icon.pluginValue, "iconColor": self.iconColor.pluginValue, "isClosed": self.isClosed.pluginValue])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EngineMessage.AssociatedThreadInfo? {
        guard case let .dictionary(fields) = value, fields.count == 5,
              fields["$type"] == .string("AssociatedThreadInfo"),
              let titleValue = fields["title"], let title = String.fromPluginValue(titleValue),
              let iconValue = fields["icon"], let icon = (Int64?).fromPluginValue(iconValue),
              let colorValue = fields["iconColor"], let color = Int32.fromPluginValue(colorValue),
              let closedValue = fields["isClosed"], let closed = Bool.fromPluginValue(closedValue) else { return nil }
        return EngineMessage.AssociatedThreadInfo(title: title, icon: icon, iconColor: color, isClosed: closed)
    }
}

extension EngineMessage.ForwardInfo: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        let author = self.author.map(EnginePeer.init)
        let source = self.source.map(EnginePeer.init)
        return .dictionary(["$type": .string("MessageForwardInfo"),
            "author": pluginEncodeValue(author, scope), "source": pluginEncodeValue(source, scope),
            "sourceMessageId": pluginEncodeValue(self.sourceMessageId, scope), "date": self.date.pluginValue,
            "authorSignature": pluginEncodeValue(self.authorSignature, scope), "psaType": pluginEncodeValue(self.psaType, scope),
            "flags": self.flags.rawValue.pluginValue])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Self? {
        guard case let .dictionary(fields) = value, fields.count == 8,
              fields["$type"] == .string("MessageForwardInfo"),
              let author = read(fields, "author", like: Optional<EnginePeer>.none, scope),
              let source = read(fields, "source", like: Optional<EnginePeer>.none, scope),
              let sourceId = read(fields, "sourceMessageId", like: Optional<EngineMessage.Id>.none, scope),
              let date = read(fields, "date", like: Int32(0), scope),
              let signature = read(fields, "authorSignature", like: Optional<String>.none, scope),
              let psa = read(fields, "psaType", like: Optional<String>.none, scope),
              let flags = read(fields, "flags", like: Int32(0), scope) else { return nil }
        return Self(author: author?._asPeer(), source: source?._asPeer(), sourceMessageId: sourceId,
                    date: date, authorSignature: signature, psaType: psa, flags: .init(rawValue: flags))
    }
}

extension TelegramCore.EngineMessage: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        return self.pluginMessageValue(in: scope, depth: 0)
    }

    private func pluginMessageValue(in scope: MellowsgramPluginSwiftObjectScope, depth: Int) -> MellowsgramPluginNativeValue {
        if depth >= 2 {
            return scope.store(self, type: "EngineMessageReference", fields: ["id": pluginEncodeValue(self.id, scope)])
        }
        let associated = self.associatedMessages.map { EngineMessage($0.1).pluginMessageValue(in: scope, depth: depth + 1) }
        return scope.store(self, type: "EngineMessage", fields: [
            "id": pluginEncodeValue(self.id, scope), "stableId": self.stableId.pluginValue,
            "stableVersion": self.stableVersion.pluginValue, "text": self.text.pluginValue,
            "timestamp": self.timestamp.pluginValue, "globallyUniqueId": pluginEncodeValue(self.globallyUniqueId, scope),
            "groupingKey": pluginEncodeValue(self.groupingKey, scope), "groupInfo": pluginEncodeValue(self.groupInfo, scope),
            "threadId": pluginEncodeValue(self.threadId, scope), "flags": self.flags.rawValue.pluginValue,
            "tags": self.tags.rawValue.pluginValue, "globalTags": self.globalTags.rawValue.pluginValue,
            "localTags": self.localTags.rawValue.pluginValue, "customTags": pluginEncodeValue(self.customTags, scope),
            "forwardInfo": pluginEncodeValue(self.forwardInfo, scope), "author": pluginEncodeValue(self.author, scope),
            "authorId": pluginEncodeValue(self.author?.id, scope),
            "attributes": .array(self.attributes.map { encodeAttribute($0, scope) }),
            "media": pluginEncodeValue(self.engineMedia, scope),
            "peers": pluginEncodeValue(Array(self.enginePeers.values), scope),
            "associatedMessages": .array(associated),
            "associatedMedia": pluginEncodeValue(self.associatedMedia, scope), "associatedStories": pluginEncodeValue(self.associatedStories, scope),
            "associatedMessageIds": pluginEncodeValue(self.associatedMessageIds, scope),
            "associatedThreadInfo": pluginEncodeValue(self.associatedThreadInfo, scope)
        ])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EngineMessage? {
        if let (original, _) = scope.resolve(value, type: "EngineMessage", editable: [], as: Self.self) { return original }
        let editable: Set<String> = ["stableVersion", "text", "timestamp", "globallyUniqueId", "groupingKey",
            "groupInfo", "threadId", "flags", "tags", "globalTags", "localTags", "customTags", "forwardInfo",
            "author", "authorId", "attributes", "media", "peers", "associatedMessages", "associatedMedia", "associatedStories", "associatedMessageIds", "associatedThreadInfo"]
        guard let (original, fields) = scope.resolve(value, type: "EngineMessage", editable: editable, as: Self.self),
              let stableVersion = read(fields, "stableVersion", like: original.stableVersion, scope),
              let text = read(fields, "text", like: original.text, scope),
              let timestamp = read(fields, "timestamp", like: original.timestamp, scope),
              let unique = read(fields, "globallyUniqueId", like: original.globallyUniqueId, scope),
              let grouping = read(fields, "groupingKey", like: original.groupingKey, scope),
              let groupInfo = read(fields, "groupInfo", like: original.groupInfo, scope),
              let thread = read(fields, "threadId", like: original.threadId, scope),
              let flags = read(fields, "flags", like: original.flags.rawValue, scope),
              let tags = read(fields, "tags", like: original.tags.rawValue, scope),
              let globalTags = read(fields, "globalTags", like: original.globalTags.rawValue, scope),
              let localTags = read(fields, "localTags", like: original.localTags.rawValue, scope),
              let customTags = read(fields, "customTags", like: original.customTags, scope),
              let forward = read(fields, "forwardInfo", like: original.forwardInfo, scope),
              var author = read(fields, "author", like: original.author, scope),
              let authorId = read(fields, "authorId", like: original.author?.id, scope),
              let media = read(fields, "media", like: original.engineMedia, scope),
              let peers = read(fields, "peers", like: Array(original.enginePeers.values), scope),
              let associatedMedia = read(fields, "associatedMedia", like: original.associatedMedia, scope),
              let associatedStories = read(fields, "associatedStories", like: original.associatedStories, scope),
              let associatedIds = read(fields, "associatedMessageIds", like: original.associatedMessageIds, scope),
              let threadInfo = read(fields, "associatedThreadInfo", like: original.associatedThreadInfo, scope),
              case let .array(attributeValues)? = fields["attributes"],
              case let .array(messageValues)? = fields["associatedMessages"] else { return nil }
        // authorId is a convenience for selecting an already supplied peer.
        if authorId != original.author?.id {
            if author?.id != authorId {
                if let authorId {
                    guard let peer = peers.first(where: { $0.id == authorId }) ?? original.enginePeers[authorId] else { return nil }
                    author = peer
                } else {
                    author = nil
                }
            }
        }
        var attributes: [EngineMessage.Attribute] = []
        for value in attributeValues {
            guard let attribute = decodeAttribute(value, scope) else { return nil }
            attributes.append(attribute)
        }
        if text != original.text {
            guard original.richText == nil else { return nil }
            attributes.removeAll { $0 is TextEntitiesMessageAttribute }
        }
        var mappedPeers: [EnginePeer.Id: EnginePeer] = [:]
        for peer in peers { mappedPeers[peer.id] = peer }
        if let author { mappedPeers[author.id] = author }
        var associated: [EngineMessage.Id: EngineMessage] = [:]
        for value in messageValues {
            let message = EngineMessage.fromPluginValue(value, in: scope)
                ?? scope.resolve(value, type: "EngineMessageReference", editable: [], as: EngineMessage.self)?.0
            guard let message else { return nil }
            associated[message.id] = message
        }
        return EngineMessage(stableId: original.stableId, stableVersion: stableVersion, id: original.id,
            globallyUniqueId: unique, groupingKey: grouping, groupInfo: groupInfo, threadId: thread,
            timestamp: timestamp, flags: .init(rawValue: flags), tags: .init(rawValue: tags),
            globalTags: .init(rawValue: globalTags), localTags: .init(rawValue: localTags), customTags: customTags,
            forwardInfo: forward, author: author, text: text, attributes: attributes, media: media,
            peers: mappedPeers, associatedMessages: associated, associatedMessageIds: associatedIds,
            associatedMedia: associatedMedia, associatedThreadInfo: threadInfo, associatedStories: associatedStories)
    }
}

extension TelegramPeerUsername: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        .dictionary(["$type": .string("TelegramPeerUsername"), "username": self.username.pluginValue, "flags": self.flags.rawValue.pluginValue])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Self? {
        guard case let .dictionary(fields) = value, fields.count == 3, fields["$type"] == .string("TelegramPeerUsername"),
              let nameValue = fields["username"], let name = String.fromPluginValue(nameValue),
              let flagsValue = fields["flags"], let flags = Int32.fromPluginValue(flagsValue) else { return nil }
        return Self(flags: .init(rawValue: flags), username: name)
    }
}

extension TelegramCore.EnginePeer: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        var fields: [String: MellowsgramPluginNativeValue] = ["id": pluginEncodeValue(self.id, scope)]
        switch self {
        case let .user(peer):
            fields["kind"] = .string("user")
            fields["firstName"] = pluginEncodeValue(peer.firstName, scope)
            fields["lastName"] = pluginEncodeValue(peer.lastName, scope)
            fields["username"] = pluginEncodeValue(peer.username, scope)
            fields["phone"] = pluginEncodeValue(peer.phone, scope)
            fields["photo"] = pluginEncodeValue(peer.photo, scope)
            fields["botInfo"] = pluginEncodeValue(peer.botInfo, scope)
            fields["restrictionInfo"] = pluginEncodeValue(peer.restrictionInfo, scope)
            fields["flags"] = pluginEncodeValue(peer.flags.rawValue, scope)
            fields["emojiStatus"] = pluginEncodeValue(peer.emojiStatus, scope)
            fields["usernames"] = pluginEncodeValue(peer.usernames, scope)
            fields["storiesHidden"] = pluginEncodeValue(peer.storiesHidden, scope)
            fields["nameColor"] = pluginEncodeValue(peer.nameColor, scope)
            fields["backgroundEmojiId"] = pluginEncodeValue(peer.backgroundEmojiId, scope)
            fields["profileColor"] = pluginEncodeValue(peer.profileColor, scope)
            fields["profileBackgroundEmojiId"] = pluginEncodeValue(peer.profileBackgroundEmojiId, scope)
            fields["subscriberCount"] = pluginEncodeValue(peer.subscriberCount, scope)
            fields["verificationIconFileId"] = pluginEncodeValue(peer.verificationIconFileId, scope)
            fields["linkedCommunityId"] = pluginEncodeValue(peer.linkedCommunityId, scope)
        case let .legacyGroup(peer):
            fields["kind"] = .string("legacyGroup")
            fields["title"] = pluginEncodeValue(peer.title, scope)
            fields["photo"] = pluginEncodeValue(peer.photo, scope)
            fields["participantCount"] = pluginEncodeValue(peer.participantCount, scope)
            fields["role"] = pluginEncodeValue(peer.role, scope)
            fields["membership"] = pluginEncodeValue(peer.membership, scope)
            fields["flags"] = pluginEncodeValue(peer.flags.rawValue, scope)
            fields["defaultBannedRights"] = pluginEncodeValue(peer.defaultBannedRights, scope)
            fields["migrationReference"] = pluginEncodeValue(peer.migrationReference, scope)
            fields["creationDate"] = pluginEncodeValue(peer.creationDate, scope)
            fields["version"] = pluginEncodeValue(peer.version, scope)
        case let .channel(peer):
            fields["kind"] = .string("channel")
            fields["title"] = pluginEncodeValue(peer.title, scope)
            fields["username"] = pluginEncodeValue(peer.username, scope)
            fields["photo"] = pluginEncodeValue(peer.photo, scope)
            fields["creationDate"] = pluginEncodeValue(peer.creationDate, scope)
            fields["version"] = pluginEncodeValue(peer.version, scope)
            fields["participationStatus"] = pluginEncodeValue(peer.participationStatus, scope)
            fields["info"] = pluginEncodeValue(peer.info, scope)
            fields["flags"] = pluginEncodeValue(peer.flags.rawValue, scope)
            fields["restrictionInfo"] = pluginEncodeValue(peer.restrictionInfo, scope)
            fields["adminRights"] = pluginEncodeValue(peer.adminRights, scope)
            fields["bannedRights"] = pluginEncodeValue(peer.bannedRights, scope)
            fields["defaultBannedRights"] = pluginEncodeValue(peer.defaultBannedRights, scope)
            fields["usernames"] = pluginEncodeValue(peer.usernames, scope)
            fields["storiesHidden"] = pluginEncodeValue(peer.storiesHidden, scope)
            fields["nameColor"] = pluginEncodeValue(peer.nameColor, scope)
            fields["backgroundEmojiId"] = pluginEncodeValue(peer.backgroundEmojiId, scope)
            fields["profileColor"] = pluginEncodeValue(peer.profileColor, scope)
            fields["profileBackgroundEmojiId"] = pluginEncodeValue(peer.profileBackgroundEmojiId, scope)
            fields["emojiStatus"] = pluginEncodeValue(peer.emojiStatus, scope)
            fields["approximateBoostLevel"] = pluginEncodeValue(peer.approximateBoostLevel, scope)
            fields["subscriptionUntilDate"] = pluginEncodeValue(peer.subscriptionUntilDate, scope)
            fields["verificationIconFileId"] = pluginEncodeValue(peer.verificationIconFileId, scope)
            fields["sendPaidMessageStars"] = pluginEncodeValue(peer.sendPaidMessageStars, scope)
            fields["linkedMonoforumId"] = pluginEncodeValue(peer.linkedMonoforumId, scope)
            fields["linkedCommunityId"] = pluginEncodeValue(peer.linkedCommunityId, scope)
        case let .community(peer):
            fields["kind"] = .string("community")
            fields["title"] = pluginEncodeValue(peer.title, scope)
            fields["photo"] = pluginEncodeValue(peer.photo, scope)
            fields["creationDate"] = pluginEncodeValue(peer.creationDate, scope)
            fields["participationStatus"] = pluginEncodeValue(peer.participationStatus, scope)
            fields["flags"] = pluginEncodeValue(peer.flags.rawValue, scope)
            fields["collapsedInDialogs"] = pluginEncodeValue(peer.collapsedInDialogs, scope)
            fields["adminRights"] = pluginEncodeValue(peer.adminRights, scope)
            fields["defaultBannedRights"] = pluginEncodeValue(peer.defaultBannedRights, scope)
        case let .secretChat(peer):
            fields["kind"] = .string("secretChat")
            fields["regularPeerId"] = pluginEncodeValue(peer.regularPeerId, scope)
            fields["creationDate"] = pluginEncodeValue(peer.creationDate, scope)
            fields["role"] = pluginEncodeValue(peer.role, scope)
            fields["messageAutoremoveTimeout"] = pluginEncodeValue(peer.messageAutoremoveTimeout, scope)
        }
        return scope.store(self, type: "EnginePeer", fields: fields)
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EnginePeer? {
        if let (original, _) = scope.resolve(value, type: "EnginePeer", editable: [], as: Self.self) { return original }
        guard let snapshot = scope.originalFields(value, type: "EnginePeer") else { return nil }
        let editable = Set(snapshot.keys).subtracting(["id", "kind"])
        guard let (original, fields) = scope.resolve(value, type: "EnginePeer", editable: editable, as: Self.self) else { return nil }
        switch original {
        case let .user(peer):
            guard let firstName = read(fields, "firstName", like: peer.firstName, scope),
                  let lastName = read(fields, "lastName", like: peer.lastName, scope),
                  let username = read(fields, "username", like: peer.username, scope),
                  let phone = read(fields, "phone", like: peer.phone, scope),
                  let photo = read(fields, "photo", like: peer.photo, scope),
                  let botInfo = read(fields, "botInfo", like: peer.botInfo, scope),
                  let restrictionInfo = read(fields, "restrictionInfo", like: peer.restrictionInfo, scope),
                  let flags = read(fields, "flags", like: peer.flags.rawValue, scope),
                  let emojiStatus = read(fields, "emojiStatus", like: peer.emojiStatus, scope),
                  let usernames = read(fields, "usernames", like: peer.usernames, scope),
                  let storiesHidden = read(fields, "storiesHidden", like: peer.storiesHidden, scope),
                  let nameColor = read(fields, "nameColor", like: peer.nameColor, scope),
                  let backgroundEmojiId = read(fields, "backgroundEmojiId", like: peer.backgroundEmojiId, scope),
                  let profileColor = read(fields, "profileColor", like: peer.profileColor, scope),
                  let profileBackgroundEmojiId = read(fields, "profileBackgroundEmojiId", like: peer.profileBackgroundEmojiId, scope),
                  let subscriberCount = read(fields, "subscriberCount", like: peer.subscriberCount, scope),
                  let verificationIconFileId = read(fields, "verificationIconFileId", like: peer.verificationIconFileId, scope),
                  let linkedCommunityId = read(fields, "linkedCommunityId", like: peer.linkedCommunityId, scope) else { return nil }
            return .user(TelegramUser(id: peer.id, accessHash: peer.accessHash, firstName: firstName, lastName: lastName, username: username, phone: phone, photo: photo, botInfo: botInfo, restrictionInfo: restrictionInfo, flags: .init(rawValue: flags), emojiStatus: emojiStatus, usernames: usernames, storiesHidden: storiesHidden, nameColor: nameColor, backgroundEmojiId: backgroundEmojiId, profileColor: profileColor, profileBackgroundEmojiId: profileBackgroundEmojiId, subscriberCount: subscriberCount, verificationIconFileId: verificationIconFileId, linkedCommunityId: linkedCommunityId))
        case let .legacyGroup(peer):
            guard let title = read(fields, "title", like: peer.title, scope),
                  let photo = read(fields, "photo", like: peer.photo, scope),
                  let participantCount = read(fields, "participantCount", like: peer.participantCount, scope),
                  let role = read(fields, "role", like: peer.role, scope),
                  let membership = read(fields, "membership", like: peer.membership, scope),
                  let flags = read(fields, "flags", like: peer.flags.rawValue, scope),
                  let defaultBannedRights = read(fields, "defaultBannedRights", like: peer.defaultBannedRights, scope),
                  let migrationReference = read(fields, "migrationReference", like: peer.migrationReference, scope),
                  let creationDate = read(fields, "creationDate", like: peer.creationDate, scope),
                  let version = read(fields, "version", like: peer.version, scope) else { return nil }
            return .legacyGroup(TelegramGroup(id: peer.id, title: title, photo: photo, participantCount: participantCount, role: role, membership: membership, flags: .init(rawValue: flags), defaultBannedRights: defaultBannedRights, migrationReference: migrationReference, creationDate: creationDate, version: version))
        case let .channel(peer):
            guard let title = read(fields, "title", like: peer.title, scope),
                  let username = read(fields, "username", like: peer.username, scope),
                  let photo = read(fields, "photo", like: peer.photo, scope),
                  let creationDate = read(fields, "creationDate", like: peer.creationDate, scope),
                  let version = read(fields, "version", like: peer.version, scope),
                  let participationStatus = read(fields, "participationStatus", like: peer.participationStatus, scope),
                  let info = read(fields, "info", like: peer.info, scope),
                  let flags = read(fields, "flags", like: peer.flags.rawValue, scope),
                  let restrictionInfo = read(fields, "restrictionInfo", like: peer.restrictionInfo, scope),
                  let adminRights = read(fields, "adminRights", like: peer.adminRights, scope),
                  let bannedRights = read(fields, "bannedRights", like: peer.bannedRights, scope),
                  let defaultBannedRights = read(fields, "defaultBannedRights", like: peer.defaultBannedRights, scope),
                  let usernames = read(fields, "usernames", like: peer.usernames, scope),
                  let storiesHidden = read(fields, "storiesHidden", like: peer.storiesHidden, scope),
                  let nameColor = read(fields, "nameColor", like: peer.nameColor, scope),
                  let backgroundEmojiId = read(fields, "backgroundEmojiId", like: peer.backgroundEmojiId, scope),
                  let profileColor = read(fields, "profileColor", like: peer.profileColor, scope),
                  let profileBackgroundEmojiId = read(fields, "profileBackgroundEmojiId", like: peer.profileBackgroundEmojiId, scope),
                  let emojiStatus = read(fields, "emojiStatus", like: peer.emojiStatus, scope),
                  let approximateBoostLevel = read(fields, "approximateBoostLevel", like: peer.approximateBoostLevel, scope),
                  let subscriptionUntilDate = read(fields, "subscriptionUntilDate", like: peer.subscriptionUntilDate, scope),
                  let verificationIconFileId = read(fields, "verificationIconFileId", like: peer.verificationIconFileId, scope),
                  let sendPaidMessageStars = read(fields, "sendPaidMessageStars", like: peer.sendPaidMessageStars, scope),
                  let linkedMonoforumId = read(fields, "linkedMonoforumId", like: peer.linkedMonoforumId, scope),
                  let linkedCommunityId = read(fields, "linkedCommunityId", like: peer.linkedCommunityId, scope) else { return nil }
            return .channel(TelegramChannel(id: peer.id, accessHash: peer.accessHash, title: title, username: username, photo: photo, creationDate: creationDate, version: version, participationStatus: participationStatus, info: info, flags: .init(rawValue: flags), restrictionInfo: restrictionInfo, adminRights: adminRights, bannedRights: bannedRights, defaultBannedRights: defaultBannedRights, usernames: usernames, storiesHidden: storiesHidden, nameColor: nameColor, backgroundEmojiId: backgroundEmojiId, profileColor: profileColor, profileBackgroundEmojiId: profileBackgroundEmojiId, emojiStatus: emojiStatus, approximateBoostLevel: approximateBoostLevel, subscriptionUntilDate: subscriptionUntilDate, verificationIconFileId: verificationIconFileId, sendPaidMessageStars: sendPaidMessageStars, linkedMonoforumId: linkedMonoforumId, linkedCommunityId: linkedCommunityId))
        case let .community(peer):
            guard let title = read(fields, "title", like: peer.title, scope),
                  let photo = read(fields, "photo", like: peer.photo, scope),
                  let creationDate = read(fields, "creationDate", like: peer.creationDate, scope),
                  let participationStatus = read(fields, "participationStatus", like: peer.participationStatus, scope),
                  let flags = read(fields, "flags", like: peer.flags.rawValue, scope),
                  let collapsedInDialogs = read(fields, "collapsedInDialogs", like: peer.collapsedInDialogs, scope),
                  let adminRights = read(fields, "adminRights", like: peer.adminRights, scope),
                  let defaultBannedRights = read(fields, "defaultBannedRights", like: peer.defaultBannedRights, scope) else { return nil }
            return .community(TelegramCommunity(id: peer.id, accessHash: peer.accessHash, title: title, photo: photo, creationDate: creationDate, participationStatus: participationStatus, flags: .init(rawValue: flags), collapsedInDialogs: collapsedInDialogs, adminRights: adminRights, defaultBannedRights: defaultBannedRights))
        case let .secretChat(peer):
            guard let regularPeerId = read(fields, "regularPeerId", like: peer.regularPeerId, scope),
                  let creationDate = read(fields, "creationDate", like: peer.creationDate, scope),
                  let role = read(fields, "role", like: peer.role, scope),
                  let messageAutoremoveTimeout = read(fields, "messageAutoremoveTimeout", like: peer.messageAutoremoveTimeout, scope) else { return nil }
            return .secretChat(TelegramSecretChat(id: peer.id, creationDate: creationDate, regularPeerId: regularPeerId, accessHash: peer.accessHash, role: role, embeddedState: peer.embeddedState, messageAutoremoveTimeout: messageAutoremoveTimeout))
        }
    }
}

private func encodeAttribute(_ attribute: EngineMessage.Attribute, _ scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
    var fields: [String: MellowsgramPluginNativeValue] = [:]
    switch attribute {
    case let value as ViewCountMessageAttribute:
        fields = ["kind": .string("viewCount"), "count": value.count.pluginValue]
    case let value as EditedMessageAttribute:
        fields = ["kind": .string("edited"), "date": value.date.pluginValue, "isHidden": value.isHidden.pluginValue]
    case let value as AuthorSignatureMessageAttribute:
        fields = ["kind": .string("authorSignature"), "signature": value.signature.pluginValue]
    case let value as EffectMessageAttribute:
        fields = ["kind": .string("effect"), "id": value.id.pluginValue]
    case let value as ConsumableContentMessageAttribute:
        fields = ["kind": .string("consumable"), "consumed": value.consumed.pluginValue]
    case let value as AutoremoveTimeoutMessageAttribute:
        fields = ["kind": .string("autoremove")]
        fields["timeout"] = pluginEncodeValue(value.timeout, scope)
        fields["countdownBeginTime"] = pluginEncodeValue(value.countdownBeginTime, scope)
    case let value as BoostCountMessageAttribute:
        fields = ["kind": .string("boostCount")]
        fields["count"] = pluginEncodeValue(value.count, scope)
    case let value as ConsumablePersonalMentionMessageAttribute:
        fields = ["kind": .string("personalMention")]
        fields["consumed"] = pluginEncodeValue(value.consumed, scope)
        fields["pending"] = pluginEncodeValue(value.pending, scope)
    case let value as DeferredCloudIdMessageAttribute:
        fields = ["kind": .string("deferredCloudId")]
        fields["id"] = pluginEncodeValue(value.id, scope)
        fields["pts"] = pluginEncodeValue(value.pts, scope)
    case let value as EmojiSearchQueryMessageAttribute:
        fields = ["kind": .string("emojiSearchQuery")]
        fields["query"] = pluginEncodeValue(value.query, scope)
    case let value as ForwardCountMessageAttribute:
        fields = ["kind": .string("forwardCount")]
        fields["count"] = pluginEncodeValue(value.count, scope)
    case let value as ForwardOptionsMessageAttribute:
        fields = ["kind": .string("forwardOptions")]
        fields["hideNames"] = pluginEncodeValue(value.hideNames, scope)
        fields["hideCaptions"] = pluginEncodeValue(value.hideCaptions, scope)
    case let value as InlineBotMessageAttribute:
        fields = ["kind": .string("inlineBot")]
        fields["peerId"] = pluginEncodeValue(value.peerId, scope)
        fields["title"] = pluginEncodeValue(value.title, scope)
    case let value as InlineBusinessBotMessageAttribute:
        fields = ["kind": .string("inlineBusinessBot")]
        fields["peerId"] = pluginEncodeValue(value.peerId, scope)
        fields["title"] = pluginEncodeValue(value.title, scope)
    case let value as OutgoingScheduleInfoMessageAttribute:
        fields = ["kind": .string("schedule")]
        fields["scheduleTime"] = pluginEncodeValue(value.scheduleTime, scope)
        fields["repeatPeriod"] = pluginEncodeValue(value.repeatPeriod, scope)
    case let value as SendAsMessageAttribute:
        fields = ["kind": .string("sendAs")]
        fields["peerId"] = pluginEncodeValue(value.peerId, scope)
    case let value as SourceReferenceMessageAttribute:
        fields = ["kind": .string("sourceReference")]
        fields["messageId"] = pluginEncodeValue(value.messageId, scope)
    case let value as ReplyMessageAttribute:
        fields = ["kind": .string("reply")]
        fields["messageId"] = pluginEncodeValue(value.messageId, scope)
        fields["threadMessageId"] = pluginEncodeValue(value.threadMessageId, scope)
        fields["quote"] = pluginEncodeValue(value.quote, scope)
        fields["isQuote"] = pluginEncodeValue(value.isQuote, scope)
        fields["innerSubject"] = pluginEncodeValue(value.innerSubject, scope)
    case let value as ReplyThreadMessageAttribute:
        fields = ["kind": .string("replyThread")]
        fields["count"] = pluginEncodeValue(value.count, scope)
        fields["latestUsers"] = pluginEncodeValue(value.latestUsers, scope)
        fields["commentsPeerId"] = pluginEncodeValue(value.commentsPeerId, scope)
        fields["maxMessageId"] = pluginEncodeValue(value.maxMessageId, scope)
        fields["maxReadMessageId"] = pluginEncodeValue(value.maxReadMessageId, scope)
    case let value as TextEntitiesMessageAttribute:
        fields = ["kind": .string("textEntities")]
        fields["entities"] = pluginEncodeValue(value.entities, scope)
    case let value as PendingProcessingMessageAttribute:
        fields = ["kind": .string("pendingProcessing")]
        fields["approximateCompletionTime"] = pluginEncodeValue(value.approximateCompletionTime, scope)
    case let value as OutgoingChatContextResultMessageAttribute:
        fields = ["kind": .string("outgoingContext")]
        fields["queryId"] = pluginEncodeValue(value.queryId, scope)
        fields["id"] = pluginEncodeValue(value.id, scope)
        fields["hideVia"] = pluginEncodeValue(value.hideVia, scope)
        fields["webpageUrl"] = pluginEncodeValue(value.webpageUrl, scope)
    default:
        fields = ["kind": .string(String(describing: type(of: attribute)))]
    }
    return scope.store(attribute, type: "MessageAttribute", fields: fields)
}

private func decodeAttribute(_ value: MellowsgramPluginNativeValue, _ scope: MellowsgramPluginSwiftObjectScope) -> EngineMessage.Attribute? {
    guard let snapshot = scope.originalFields(value, type: "MessageAttribute") else { return nil }
    let editable = Set(snapshot.keys).subtracting(["kind"])
    guard let (original, fields) = scope.resolve(value, type: "MessageAttribute", editable: editable, as: Any.self) else { return nil }
    switch original {
    case is ViewCountMessageAttribute:
        guard let count = read(fields, "count", like: Int(0), scope), count >= 0, count <= Int(Int32.max) else { return nil }
        return ViewCountMessageAttribute(count: count)
    case is EditedMessageAttribute:
        guard let date = read(fields, "date", like: Int32(0), scope),
              let hidden = read(fields, "isHidden", like: false, scope) else { return nil }
        return EditedMessageAttribute(date: date, isHidden: hidden)
    case is AuthorSignatureMessageAttribute:
        guard let signature = read(fields, "signature", like: "", scope) else { return nil }
        return AuthorSignatureMessageAttribute(signature: signature)
    case is EffectMessageAttribute:
        guard let id = read(fields, "id", like: Int64(0), scope) else { return nil }
        return EffectMessageAttribute(id: id)
    case is ConsumableContentMessageAttribute:
        guard let consumed = read(fields, "consumed", like: false, scope) else { return nil }
        return ConsumableContentMessageAttribute(consumed: consumed)
    case let original as AutoremoveTimeoutMessageAttribute:
        guard let timeout = read(fields, "timeout", like: original.timeout, scope),
              let countdownBeginTime = read(fields, "countdownBeginTime", like: original.countdownBeginTime, scope) else { return nil }
        return AutoremoveTimeoutMessageAttribute(timeout: timeout, countdownBeginTime: countdownBeginTime)
    case let original as BoostCountMessageAttribute:
        guard let count = read(fields, "count", like: original.count, scope) else { return nil }
        return BoostCountMessageAttribute(count: count)
    case let original as ConsumablePersonalMentionMessageAttribute:
        guard let consumed = read(fields, "consumed", like: original.consumed, scope),
              let pending = read(fields, "pending", like: original.pending, scope) else { return nil }
        return ConsumablePersonalMentionMessageAttribute(consumed: consumed, pending: pending)
    case let original as DeferredCloudIdMessageAttribute:
        guard let id = read(fields, "id", like: original.id, scope),
              let pts = read(fields, "pts", like: original.pts, scope) else { return nil }
        return DeferredCloudIdMessageAttribute(id: id, pts: pts)
    case let original as EmojiSearchQueryMessageAttribute:
        guard let query = read(fields, "query", like: original.query, scope) else { return nil }
        return EmojiSearchQueryMessageAttribute(query: query)
    case let original as ForwardCountMessageAttribute:
        guard let count = read(fields, "count", like: original.count, scope) else { return nil }
        return ForwardCountMessageAttribute(count: count)
    case let original as ForwardOptionsMessageAttribute:
        guard let hideNames = read(fields, "hideNames", like: original.hideNames, scope),
              let hideCaptions = read(fields, "hideCaptions", like: original.hideCaptions, scope) else { return nil }
        return ForwardOptionsMessageAttribute(hideNames: hideNames, hideCaptions: hideCaptions)
    case let original as InlineBotMessageAttribute:
        guard let peerId = read(fields, "peerId", like: original.peerId, scope),
              let title = read(fields, "title", like: original.title, scope) else { return nil }
        return InlineBotMessageAttribute(peerId: peerId, title: title)
    case let original as InlineBusinessBotMessageAttribute:
        guard let peerId = read(fields, "peerId", like: original.peerId, scope),
              let title = read(fields, "title", like: original.title, scope) else { return nil }
        return InlineBusinessBotMessageAttribute(peerId: peerId, title: title)
    case let original as OutgoingScheduleInfoMessageAttribute:
        guard let scheduleTime = read(fields, "scheduleTime", like: original.scheduleTime, scope),
              let repeatPeriod = read(fields, "repeatPeriod", like: original.repeatPeriod, scope) else { return nil }
        return OutgoingScheduleInfoMessageAttribute(scheduleTime: scheduleTime, repeatPeriod: repeatPeriod)
    case let original as SendAsMessageAttribute:
        guard let peerId = read(fields, "peerId", like: original.peerId, scope) else { return nil }
        return SendAsMessageAttribute(peerId: peerId)
    case let original as SourceReferenceMessageAttribute:
        guard let messageId = read(fields, "messageId", like: original.messageId, scope) else { return nil }
        return SourceReferenceMessageAttribute(messageId: messageId)
    case let original as ReplyMessageAttribute:
        guard let messageId = read(fields, "messageId", like: original.messageId, scope),
              let threadMessageId = read(fields, "threadMessageId", like: original.threadMessageId, scope),
              let quote = read(fields, "quote", like: original.quote, scope),
              let isQuote = read(fields, "isQuote", like: original.isQuote, scope),
              let innerSubject = read(fields, "innerSubject", like: original.innerSubject, scope) else { return nil }
        return ReplyMessageAttribute(messageId: messageId, threadMessageId: threadMessageId, quote: quote, isQuote: isQuote, innerSubject: innerSubject)
    case let original as ReplyThreadMessageAttribute:
        guard let count = read(fields, "count", like: original.count, scope),
              let latestUsers = read(fields, "latestUsers", like: original.latestUsers, scope),
              let commentsPeerId = read(fields, "commentsPeerId", like: original.commentsPeerId, scope),
              let maxMessageId = read(fields, "maxMessageId", like: original.maxMessageId, scope),
              let maxReadMessageId = read(fields, "maxReadMessageId", like: original.maxReadMessageId, scope) else { return nil }
        return ReplyThreadMessageAttribute(count: count, latestUsers: latestUsers, commentsPeerId: commentsPeerId, maxMessageId: maxMessageId, maxReadMessageId: maxReadMessageId)
    case let original as TextEntitiesMessageAttribute:
        guard let entities = read(fields, "entities", like: original.entities, scope) else { return nil }
        return TextEntitiesMessageAttribute(entities: entities)
    case let original as PendingProcessingMessageAttribute:
        guard let approximateCompletionTime = read(fields, "approximateCompletionTime", like: original.approximateCompletionTime, scope) else { return nil }
        return PendingProcessingMessageAttribute(approximateCompletionTime: approximateCompletionTime)
    case let original as OutgoingChatContextResultMessageAttribute:
        guard let queryId = read(fields, "queryId", like: original.queryId, scope),
              let id = read(fields, "id", like: original.id, scope),
              let hideVia = read(fields, "hideVia", like: original.hideVia, scope),
              let webpageUrl = read(fields, "webpageUrl", like: original.webpageUrl, scope) else { return nil }
        return OutgoingChatContextResultMessageAttribute(queryId: queryId, id: id, hideVia: hideVia, webpageUrl: webpageUrl)
    default:
        return original as? EngineMessage.Attribute
    }
}

extension TelegramCore.EngineMedia: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        var fields: [String: MellowsgramPluginNativeValue] = [:]
        switch self {
        case let .image(media):
            fields["kind"] = .string("image")
            fields["representations"] = pluginEncodeValue(media.representations, scope)
            fields["videoRepresentations"] = pluginEncodeValue(media.videoRepresentations, scope)
            fields["immediateThumbnailData"] = pluginEncodeValue(media.immediateThumbnailData, scope)
            fields["emojiMarkup"] = pluginEncodeValue(media.emojiMarkup, scope)
            fields["flags"] = pluginEncodeValue(media.flags.rawValue, scope)
            fields["video"] = pluginEncodeValue(media.video, scope)
        case let .file(media):
            fields["kind"] = .string("file")
            fields["payload"] = pluginEncodeValue(media, scope)
        case let .geo(media):
            fields["kind"] = .string("geo")
            fields["latitude"] = pluginEncodeValue(media.latitude, scope)
            fields["longitude"] = pluginEncodeValue(media.longitude, scope)
            fields["heading"] = pluginEncodeValue(media.heading, scope)
            fields["accuracyRadius"] = pluginEncodeValue(media.accuracyRadius, scope)
            fields["liveBroadcastingTimeout"] = pluginEncodeValue(media.liveBroadcastingTimeout, scope)
            fields["liveProximityNotificationRadius"] = pluginEncodeValue(media.liveProximityNotificationRadius, scope)
        case let .contact(media):
            fields["kind"] = .string("contact")
            fields["firstName"] = pluginEncodeValue(media.firstName, scope)
            fields["lastName"] = pluginEncodeValue(media.lastName, scope)
            fields["phoneNumber"] = pluginEncodeValue(media.phoneNumber, scope)
            fields["peerId"] = pluginEncodeValue(media.peerId, scope)
            fields["vCardData"] = pluginEncodeValue(media.vCardData, scope)
        case let .action(media):
            fields["kind"] = .string("action")
            fields["action"] = pluginEncodeValue(media.action, scope)
        case let .dice(media):
            fields["kind"] = .string("dice")
            fields["emoji"] = pluginEncodeValue(media.emoji, scope)
            fields["tonAmount"] = pluginEncodeValue(media.tonAmount, scope)
            fields["value"] = pluginEncodeValue(media.value, scope)
        case let .expiredContent(media):
            fields["kind"] = .string("expiredContent")
            fields["data"] = pluginEncodeValue(media.data.rawValue, scope)
        case let .game(media):
            fields["kind"] = .string("game")
            fields["name"] = pluginEncodeValue(media.name, scope)
            fields["title"] = pluginEncodeValue(media.title, scope)
            fields["description"] = pluginEncodeValue(media.description, scope)
            fields["image"] = pluginEncodeValue(media.image, scope)
            fields["file"] = pluginEncodeValue(media.file, scope)
        case let .invoice(media):
            fields["kind"] = .string("invoice")
            fields["title"] = pluginEncodeValue(media.title, scope)
            fields["description"] = pluginEncodeValue(media.description, scope)
            fields["photo"] = pluginEncodeValue(media.photo, scope)
            fields["receiptMessageId"] = pluginEncodeValue(media.receiptMessageId, scope)
            fields["currency"] = pluginEncodeValue(media.currency, scope)
            fields["totalAmount"] = pluginEncodeValue(media.totalAmount, scope)
            fields["startParam"] = pluginEncodeValue(media.startParam, scope)
            fields["extendedMedia"] = pluginEncodeValue(media.extendedMedia, scope)
            fields["subscriptionPeriod"] = pluginEncodeValue(media.subscriptionPeriod, scope)
            fields["flags"] = pluginEncodeValue(media.flags.rawValue, scope)
            fields["version"] = pluginEncodeValue(media.version, scope)
        case let .poll(media):
            fields["kind"] = .string("poll")
            fields["publicity"] = pluginEncodeValue(media.publicity, scope)
            fields["mediaKind"] = pluginEncodeValue(media.kind, scope)
            fields["text"] = pluginEncodeValue(media.text, scope)
            fields["textEntities"] = pluginEncodeValue(media.textEntities, scope)
            fields["options"] = pluginEncodeValue(media.options, scope)
            fields["correctAnswers"] = pluginEncodeValue(media.correctAnswers, scope)
            fields["results"] = pluginEncodeValue(media.results, scope)
            fields["isClosed"] = pluginEncodeValue(media.isClosed, scope)
            fields["deadlineTimeout"] = pluginEncodeValue(media.deadlineTimeout, scope)
            fields["deadlineDate"] = pluginEncodeValue(media.deadlineDate, scope)
            fields["openAnswers"] = pluginEncodeValue(media.openAnswers, scope)
            fields["revotingDisabled"] = pluginEncodeValue(media.revotingDisabled, scope)
            fields["shuffleAnswers"] = pluginEncodeValue(media.shuffleAnswers, scope)
            fields["hideResultsUntilClose"] = pluginEncodeValue(media.hideResultsUntilClose, scope)
            fields["isCreator"] = pluginEncodeValue(media.isCreator, scope)
            fields["attachedMedia"] = pluginEncodeValue(media.attachedMedia, scope)
            fields["restrictToSubscribers"] = pluginEncodeValue(media.restrictToSubscribers, scope)
            fields["countries"] = pluginEncodeValue(media.countries, scope)
        case let .unsupported(media):
            fields["kind"] = .string("unsupported")
            fields["payload"] = pluginEncodeValue(media, scope)
        case let .webFile(media):
            fields["kind"] = .string("webFile")
            fields["mimeType"] = pluginEncodeValue(media.mimeType, scope)
            fields["size"] = pluginEncodeValue(media.size, scope)
            fields["attributes"] = pluginEncodeValue(media.attributes, scope)
        case let .webpage(media):
            fields["kind"] = .string("webpage")
            fields["content"] = pluginEncodeValue(media.content, scope)
        case let .story(media):
            fields["kind"] = .string("story")
            fields["storyId"] = pluginEncodeValue(media.storyId, scope)
            fields["isMention"] = pluginEncodeValue(media.isMention, scope)
        case let .giveaway(media):
            fields["kind"] = .string("giveaway")
            fields["flags"] = pluginEncodeValue(media.flags.rawValue, scope)
            fields["channelPeerIds"] = pluginEncodeValue(media.channelPeerIds, scope)
            fields["countries"] = pluginEncodeValue(media.countries, scope)
            fields["quantity"] = pluginEncodeValue(media.quantity, scope)
            fields["prize"] = pluginEncodeValue(media.prize, scope)
            fields["untilDate"] = pluginEncodeValue(media.untilDate, scope)
            fields["prizeDescription"] = pluginEncodeValue(media.prizeDescription, scope)
        case let .giveawayResults(media):
            fields["kind"] = .string("giveawayResults")
            fields["flags"] = pluginEncodeValue(media.flags.rawValue, scope)
            fields["launchMessageId"] = pluginEncodeValue(media.launchMessageId, scope)
            fields["additionalChannelsCount"] = pluginEncodeValue(media.additionalChannelsCount, scope)
            fields["winnersPeerIds"] = pluginEncodeValue(media.winnersPeerIds, scope)
            fields["winnersCount"] = pluginEncodeValue(media.winnersCount, scope)
            fields["unclaimedCount"] = pluginEncodeValue(media.unclaimedCount, scope)
            fields["prize"] = pluginEncodeValue(media.prize, scope)
            fields["untilDate"] = pluginEncodeValue(media.untilDate, scope)
            fields["prizeDescription"] = pluginEncodeValue(media.prizeDescription, scope)
        case let .paidContent(media):
            fields["kind"] = .string("paidContent")
            fields["amount"] = pluginEncodeValue(media.amount, scope)
            fields["extendedMedia"] = pluginEncodeValue(media.extendedMedia, scope)
        case let .todo(media):
            fields["kind"] = .string("todo")
            fields["flags"] = pluginEncodeValue(media.flags.rawValue, scope)
            fields["text"] = pluginEncodeValue(media.text, scope)
            fields["textEntities"] = pluginEncodeValue(media.textEntities, scope)
            fields["items"] = pluginEncodeValue(media.items, scope)
            fields["completions"] = pluginEncodeValue(media.completions, scope)
        case let .liveStream(media):
            fields["kind"] = .string("liveStream")
            fields["mediaKind"] = pluginEncodeValue(media.kind, scope)
        case let .widget(media):
            fields["kind"] = .string("widget")
            fields["width"] = pluginEncodeValue(media.width, scope)
            fields["height"] = pluginEncodeValue(media.height, scope)
            fields["isCopy"] = pluginEncodeValue(media.isCopy, scope)
            fields["canQuery"] = pluginEncodeValue(media.canQuery, scope)
            fields["backgroundQuery"] = pluginEncodeValue(media.backgroundQuery, scope)
            fields["invertMedia"] = pluginEncodeValue(media.invertMedia, scope)
        case let .custom(media):
            fields["kind"] = .string("custom")
            fields["payload"] = pluginEncodeValue(media, scope)
        }
        return scope.store(self, type: "EngineMedia", fields: fields)
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EngineMedia? {
        if let (original, _) = scope.resolve(value, type: "EngineMedia", editable: [], as: Self.self) { return original }
        guard let snapshot = scope.originalFields(value, type: "EngineMedia") else { return nil }
        let editable = Set(snapshot.keys).subtracting(["kind"])
        guard let (original, fields) = scope.resolve(value, type: "EngineMedia", editable: editable, as: Self.self) else { return nil }
        switch original {
        case let .image(media):
            guard let representations = read(fields, "representations", like: media.representations, scope),
                  let videoRepresentations = read(fields, "videoRepresentations", like: media.videoRepresentations, scope),
                  let immediateThumbnailData = read(fields, "immediateThumbnailData", like: media.immediateThumbnailData, scope),
                  let emojiMarkup = read(fields, "emojiMarkup", like: media.emojiMarkup, scope),
                  let flags = read(fields, "flags", like: media.flags.rawValue, scope),
                  let video = read(fields, "video", like: media.video, scope) else { return nil }
            return .image(TelegramMediaImage(imageId: media.imageId, representations: representations, videoRepresentations: videoRepresentations, immediateThumbnailData: immediateThumbnailData, emojiMarkup: emojiMarkup, reference: media.reference, partialReference: media.partialReference, flags: .init(rawValue: flags), video: video))
        case let .file(media):
            guard let payload = read(fields, "payload", like: media, scope) else { return nil }
            return .file(payload)
        case let .geo(media):
            guard let latitude = read(fields, "latitude", like: media.latitude, scope), latitude.isFinite, (-90.0...90.0).contains(latitude),
                  let longitude = read(fields, "longitude", like: media.longitude, scope), longitude.isFinite, (-180.0...180.0).contains(longitude),
                  let heading = read(fields, "heading", like: media.heading, scope),
                  let accuracy = read(fields, "accuracyRadius", like: media.accuracyRadius, scope),
                  let timeout = read(fields, "liveBroadcastingTimeout", like: media.liveBroadcastingTimeout, scope),
                  let radius = read(fields, "liveProximityNotificationRadius", like: media.liveProximityNotificationRadius, scope) else { return nil }
            return .geo(TelegramMediaMap(latitude: latitude, longitude: longitude, heading: heading, accuracyRadius: accuracy,
                                         venue: media.venue, address: media.address, liveBroadcastingTimeout: timeout,
                                         liveProximityNotificationRadius: radius))
        case let .contact(media):
            guard let first = read(fields, "firstName", like: media.firstName, scope),
                  let last = read(fields, "lastName", like: media.lastName, scope),
                  let phone = read(fields, "phoneNumber", like: media.phoneNumber, scope),
                  let peerId = read(fields, "peerId", like: media.peerId, scope),
                  let vCard = read(fields, "vCardData", like: media.vCardData, scope) else { return nil }
            return .contact(TelegramMediaContact(firstName: first, lastName: last, phoneNumber: phone, peerId: peerId, vCardData: vCard))
        case let .action(media):
            guard let action = read(fields, "action", like: media.action, scope) else { return nil }
            return .action(TelegramMediaAction(action: action))
        case let .dice(media):
            guard let emoji = read(fields, "emoji", like: media.emoji, scope),
                  let amount = read(fields, "tonAmount", like: media.tonAmount, scope),
                  let number = read(fields, "value", like: media.value, scope) else { return nil }
            return .dice(TelegramMediaDice(emoji: emoji, tonAmount: amount, value: number, gameOutcome: media.gameOutcome))
        case let .expiredContent(media):
            guard let data = read(fields, "data", like: media.data.rawValue, scope) else { return nil }
            guard let data = TelegramMediaExpiredContentData(rawValue: data) else { return nil }
            return .expiredContent(TelegramMediaExpiredContent(data: data))
        case let .game(media):
            guard let name = read(fields, "name", like: media.name, scope),
                  let title = read(fields, "title", like: media.title, scope),
                  let description = read(fields, "description", like: media.description, scope),
                  let image = read(fields, "image", like: media.image, scope),
                  let file = read(fields, "file", like: media.file, scope) else { return nil }
            return .game(TelegramMediaGame(gameId: media.gameId, accessHash: media.accessHash, name: name, title: title, description: description, image: image, file: file))
        case let .invoice(media):
            guard let title = read(fields, "title", like: media.title, scope),
                  let description = read(fields, "description", like: media.description, scope),
                  let photo = read(fields, "photo", like: media.photo, scope),
                  let receiptMessageId = read(fields, "receiptMessageId", like: media.receiptMessageId, scope),
                  let currency = read(fields, "currency", like: media.currency, scope),
                  let totalAmount = read(fields, "totalAmount", like: media.totalAmount, scope),
                  let startParam = read(fields, "startParam", like: media.startParam, scope),
                  let extendedMedia = read(fields, "extendedMedia", like: media.extendedMedia, scope),
                  let subscriptionPeriod = read(fields, "subscriptionPeriod", like: media.subscriptionPeriod, scope),
                  let flags = read(fields, "flags", like: media.flags.rawValue, scope),
                  let version = read(fields, "version", like: media.version, scope) else { return nil }
            return .invoice(TelegramMediaInvoice(title: title, description: description, photo: photo, receiptMessageId: receiptMessageId, currency: currency, totalAmount: totalAmount, startParam: startParam, extendedMedia: extendedMedia, subscriptionPeriod: subscriptionPeriod, flags: .init(rawValue: flags), version: version))
        case let .poll(media):
            guard let publicity = read(fields, "publicity", like: media.publicity, scope),
                  let kind = read(fields, "mediaKind", like: media.kind, scope),
                  let text = read(fields, "text", like: media.text, scope),
                  let textEntities = read(fields, "textEntities", like: media.textEntities, scope),
                  let options = read(fields, "options", like: media.options, scope),
                  let correctAnswers = read(fields, "correctAnswers", like: media.correctAnswers, scope),
                  let results = read(fields, "results", like: media.results, scope),
                  let isClosed = read(fields, "isClosed", like: media.isClosed, scope),
                  let deadlineTimeout = read(fields, "deadlineTimeout", like: media.deadlineTimeout, scope),
                  let deadlineDate = read(fields, "deadlineDate", like: media.deadlineDate, scope),
                  let openAnswers = read(fields, "openAnswers", like: media.openAnswers, scope),
                  let revotingDisabled = read(fields, "revotingDisabled", like: media.revotingDisabled, scope),
                  let shuffleAnswers = read(fields, "shuffleAnswers", like: media.shuffleAnswers, scope),
                  let hideResultsUntilClose = read(fields, "hideResultsUntilClose", like: media.hideResultsUntilClose, scope),
                  let isCreator = read(fields, "isCreator", like: media.isCreator, scope),
                  let attachedMedia = read(fields, "attachedMedia", like: media.attachedMedia, scope),
                  let restrictToSubscribers = read(fields, "restrictToSubscribers", like: media.restrictToSubscribers, scope),
                  let countries = read(fields, "countries", like: media.countries, scope) else { return nil }
            return .poll(TelegramMediaPoll(pollId: media.pollId, publicity: publicity, kind: kind, text: text, textEntities: textEntities, options: options, correctAnswers: correctAnswers, results: results, isClosed: isClosed, deadlineTimeout: deadlineTimeout, deadlineDate: deadlineDate, pollHash: media.pollHash, openAnswers: openAnswers, revotingDisabled: revotingDisabled, shuffleAnswers: shuffleAnswers, hideResultsUntilClose: hideResultsUntilClose, isCreator: isCreator, attachedMedia: attachedMedia, restrictToSubscribers: restrictToSubscribers, countries: countries))
        case let .unsupported(media):
            guard let payload = read(fields, "payload", like: media, scope) else { return nil }
            return .unsupported(payload)
        case let .webFile(media):
            guard let mimeType = read(fields, "mimeType", like: media.mimeType, scope),
                  let size = read(fields, "size", like: media.size, scope),
                  let attributes = read(fields, "attributes", like: media.attributes, scope) else { return nil }
            return .webFile(TelegramMediaWebFile(resource: media.resource, mimeType: mimeType, size: size, attributes: attributes))
        case let .webpage(media):
            guard let content = read(fields, "content", like: media.content, scope) else { return nil }
            return .webpage(TelegramMediaWebpage(webpageId: media.webpageId, content: content))
        case let .story(media):
            guard let storyId = read(fields, "storyId", like: media.storyId, scope),
                  let isMention = read(fields, "isMention", like: media.isMention, scope) else { return nil }
            return .story(TelegramMediaStory(storyId: storyId, isMention: isMention))
        case let .giveaway(media):
            guard let flags = read(fields, "flags", like: media.flags.rawValue, scope),
                  let channelPeerIds = read(fields, "channelPeerIds", like: media.channelPeerIds, scope),
                  let countries = read(fields, "countries", like: media.countries, scope),
                  let quantity = read(fields, "quantity", like: media.quantity, scope),
                  let prize = read(fields, "prize", like: media.prize, scope),
                  let untilDate = read(fields, "untilDate", like: media.untilDate, scope),
                  let prizeDescription = read(fields, "prizeDescription", like: media.prizeDescription, scope) else { return nil }
            return .giveaway(TelegramMediaGiveaway(flags: .init(rawValue: flags), channelPeerIds: channelPeerIds, countries: countries, quantity: quantity, prize: prize, untilDate: untilDate, prizeDescription: prizeDescription))
        case let .giveawayResults(media):
            guard let flags = read(fields, "flags", like: media.flags.rawValue, scope),
                  let launchMessageId = read(fields, "launchMessageId", like: media.launchMessageId, scope),
                  let additionalChannelsCount = read(fields, "additionalChannelsCount", like: media.additionalChannelsCount, scope),
                  let winnersPeerIds = read(fields, "winnersPeerIds", like: media.winnersPeerIds, scope),
                  let winnersCount = read(fields, "winnersCount", like: media.winnersCount, scope),
                  let unclaimedCount = read(fields, "unclaimedCount", like: media.unclaimedCount, scope),
                  let prize = read(fields, "prize", like: media.prize, scope),
                  let untilDate = read(fields, "untilDate", like: media.untilDate, scope),
                  let prizeDescription = read(fields, "prizeDescription", like: media.prizeDescription, scope) else { return nil }
            return .giveawayResults(TelegramMediaGiveawayResults(flags: .init(rawValue: flags), launchMessageId: launchMessageId, additionalChannelsCount: additionalChannelsCount, winnersPeerIds: winnersPeerIds, winnersCount: winnersCount, unclaimedCount: unclaimedCount, prize: prize, untilDate: untilDate, prizeDescription: prizeDescription))
        case let .paidContent(media):
            guard let amount = read(fields, "amount", like: media.amount, scope),
                  let extendedMedia = read(fields, "extendedMedia", like: media.extendedMedia, scope) else { return nil }
            return .paidContent(TelegramMediaPaidContent(amount: amount, extendedMedia: extendedMedia))
        case let .todo(media):
            guard let flags = read(fields, "flags", like: media.flags.rawValue, scope),
                  let text = read(fields, "text", like: media.text, scope),
                  let textEntities = read(fields, "textEntities", like: media.textEntities, scope),
                  let items = read(fields, "items", like: media.items, scope),
                  let completions = read(fields, "completions", like: media.completions, scope) else { return nil }
            return .todo(TelegramMediaTodo(flags: .init(rawValue: flags), text: text, textEntities: textEntities, items: items, completions: completions))
        case let .liveStream(media):
            guard let kind = read(fields, "mediaKind", like: media.kind, scope) else { return nil }
            return .liveStream(TelegramMediaLiveStream(call: media.call, kind: kind))
        case let .widget(media):
            guard let width = read(fields, "width", like: media.width, scope), width >= 0,
                  let height = read(fields, "height", like: media.height, scope), height >= 0,
                  let isCopy = read(fields, "isCopy", like: media.isCopy, scope),
                  let canQuery = read(fields, "canQuery", like: media.canQuery, scope),
                  let backgroundQuery = read(fields, "backgroundQuery", like: media.backgroundQuery, scope),
                  let invertMedia = read(fields, "invertMedia", like: media.invertMedia, scope) else { return nil }
            return .widget(TelegramMediaWidget(width: width, height: height, payload: media.payload, isCopy: isCopy, canQuery: canQuery, backgroundQuery: backgroundQuery, chatData: media.chatData, publicData: media.publicData, publicDataHash: media.publicDataHash, widgetId: media.widgetId, invertMedia: invertMedia))
        case let .custom(media):
            guard let payload = read(fields, "payload", like: media, scope) else { return nil }
            return .custom(payload)
        }
    }
}

// Postbox-backed Codable types can contain binary archives. Rebuild files and
// quotes from typed fields instead of accepting arbitrary serialized archives.
extension TelegramMediaFile: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        scope.store(self, type: "TelegramMediaFile", fields: [
            "mimeType": pluginEncodeValue(self.mimeType, scope), "size": pluginEncodeValue(self.size, scope),
            "attributes": pluginEncodeValue(self.attributes, scope), "previewRepresentations": pluginEncodeValue(self.previewRepresentations, scope),
            "videoThumbnails": pluginEncodeValue(self.videoThumbnails, scope), "videoCover": pluginEncodeValue(self.videoCover, scope),
            "immediateThumbnailData": pluginEncodeValue(self.immediateThumbnailData, scope),
            "alternativeRepresentations": pluginEncodeValue(self.alternativeRepresentations, scope)
        ])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> TelegramMediaFile? {
        if let (original, _) = scope.resolve(value, type: "TelegramMediaFile", editable: [], as: TelegramMediaFile.self) { return original }
        let editable: Set<String> = ["mimeType", "size", "attributes", "previewRepresentations", "videoThumbnails", "videoCover", "immediateThumbnailData", "alternativeRepresentations"]
        guard let (original, fields) = scope.resolve(value, type: "TelegramMediaFile", editable: editable, as: TelegramMediaFile.self),
              let mime = read(fields, "mimeType", like: original.mimeType, scope),
              let size = read(fields, "size", like: original.size, scope), size.map({ $0 >= 0 }) ?? true,
              let attributes = read(fields, "attributes", like: original.attributes, scope),
              let previews = read(fields, "previewRepresentations", like: original.previewRepresentations, scope),
              let thumbnails = read(fields, "videoThumbnails", like: original.videoThumbnails, scope),
              let cover = read(fields, "videoCover", like: original.videoCover, scope),
              let thumbnailData = read(fields, "immediateThumbnailData", like: original.immediateThumbnailData, scope),
              let alternatives = read(fields, "alternativeRepresentations", like: original.alternativeRepresentations, scope) else { return nil }
        return TelegramMediaFile(fileId: original.fileId, partialReference: original.partialReference, resource: original.resource,
            previewRepresentations: previews, videoThumbnails: thumbnails, videoCover: cover,
            immediateThumbnailData: thumbnailData, mimeType: mime, size: size, attributes: attributes,
            alternativeRepresentations: alternatives)
    }
}

extension EngineMessageReplyQuote: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        scope.store(self, type: "EngineMessageReplyQuote", fields: [
            "text": pluginEncodeValue(self.text, scope), "offset": pluginEncodeValue(self.offset, scope), "entities": pluginEncodeValue(self.entities, scope),
            "media": pluginEncodeValue(self.media, scope), "richText": pluginEncodeValue(self.richText, scope)
        ])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EngineMessageReplyQuote? {
        if let (original, _) = scope.resolve(value, type: "EngineMessageReplyQuote", editable: [], as: EngineMessageReplyQuote.self) { return original }
        let editable: Set<String> = ["text", "offset", "entities", "media", "richText"]
        guard let (original, fields) = scope.resolve(value, type: "EngineMessageReplyQuote", editable: editable, as: EngineMessageReplyQuote.self),
              let text = read(fields, "text", like: original.text, scope),
              let offset = read(fields, "offset", like: original.offset, scope),
              let entities = read(fields, "entities", like: original.entities, scope),
              let media = read(fields, "media", like: original.media, scope),
              let richText = read(fields, "richText", like: original.richText, scope) else { return nil }
        return EngineMessageReplyQuote(text: text, offset: offset, entities: entities, media: media, richText: richText)
    }
}

extension EngineRenderedPeer: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        scope.store(self, type: "EngineRenderedPeer", fields: [
            "peerId": pluginEncodeValue(self.peerId, scope), "peers": pluginEncodeValue(Array(self.peers.values), scope),
            "associatedMedia": pluginEncodeValue(self.associatedMedia, scope)
        ])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EngineRenderedPeer? {
        if let (original, _) = scope.resolve(value, type: "EngineRenderedPeer", editable: [], as: EngineRenderedPeer.self) { return original }
        guard let (original, fields) = scope.resolve(value, type: "EngineRenderedPeer", editable: ["peerId", "peers", "associatedMedia"], as: EngineRenderedPeer.self),
              let peerId = read(fields, "peerId", like: original.peerId, scope),
              let peers = read(fields, "peers", like: Array(original.peers.values), scope),
              let media = read(fields, "associatedMedia", like: original.associatedMedia, scope) else { return nil }
        var mapped: [EnginePeer.Id: EnginePeer] = [:]
        for peer in peers { mapped[peer.id] = peer }
        guard mapped[peerId] != nil else { return nil }
        return EngineRenderedPeer(peerId: peerId, peers: mapped, associatedMedia: media)
    }
}

extension UserPresenceStatus: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        switch self {
        case .none: return .dictionary(["$type": .string("UserPresenceStatus"), "kind": .string("none")])
        case let .present(until): return .dictionary(["$type": .string("UserPresenceStatus"), "kind": .string("present"), "until": until.pluginValue])
        case let .recently(hidden): return .dictionary(["$type": .string("UserPresenceStatus"), "kind": .string("recently"), "isHidden": hidden.pluginValue])
        case let .lastWeek(hidden): return .dictionary(["$type": .string("UserPresenceStatus"), "kind": .string("lastWeek"), "isHidden": hidden.pluginValue])
        case let .lastMonth(hidden): return .dictionary(["$type": .string("UserPresenceStatus"), "kind": .string("lastMonth"), "isHidden": hidden.pluginValue])
        }
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Self? {
        guard case let .dictionary(fields) = value, fields["$type"] == .string("UserPresenceStatus"),
              case let .string(kind)? = fields["kind"] else { return nil }
        if kind == "none", fields.count == 2 { return UserPresenceStatus.none }
        guard fields.count == 3 else { return nil }
        if kind == "present", let field = fields["until"], let until = Int32.fromPluginValue(field) { return .present(until: until) }
        guard let field = fields["isHidden"], let hidden = Bool.fromPluginValue(field) else { return nil }
        switch kind {
        case "recently": return .recently(isHidden: hidden)
        case "lastWeek": return .lastWeek(isHidden: hidden)
        case "lastMonth": return .lastMonth(isHidden: hidden)
        default: return nil
        }
    }
}

extension TelegramUserPresence: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        .dictionary(["$type": .string("TelegramUserPresence"), "status": pluginEncodeValue(self.status, scope), "lastActivity": self.lastActivity.pluginValue])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> TelegramUserPresence? {
        guard case let .dictionary(fields) = value, fields.count == 3, fields["$type"] == .string("TelegramUserPresence"),
              let statusValue = fields["status"],
              let status = UserPresenceStatus.fromPluginValue(statusValue, in: scope),
              let activity = read(fields, "lastActivity", like: Int32(0), scope) else { return nil }
        return TelegramUserPresence(status: status, lastActivity: activity)
    }
}

extension EnginePeer.Presence: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        let status: UserPresenceStatus
        switch self.status {
        case let .present(until): status = .present(until: until)
        case let .recently(hidden): status = .recently(isHidden: hidden)
        case let .lastWeek(hidden): status = .lastWeek(isHidden: hidden)
        case let .lastMonth(hidden): status = .lastMonth(isHidden: hidden)
        case .longTimeAgo: status = .none
        }
        return .dictionary(["$type": .string("EnginePeerPresence"), "status": pluginEncodeValue(status, scope), "lastActivity": self.lastActivity.pluginValue])
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> Self? {
        guard case let .dictionary(fields) = value, fields.count == 3, fields["$type"] == .string("EnginePeerPresence"),
              let statusValue = fields["status"],
              let status = UserPresenceStatus.fromPluginValue(statusValue, in: scope),
              let activity = read(fields, "lastActivity", like: Int32(0), scope) else { return nil }
        let result: Status
        switch status {
        case let .present(until): result = .present(until: until)
        case let .recently(hidden): result = .recently(isHidden: hidden)
        case let .lastWeek(hidden): result = .lastWeek(isHidden: hidden)
        case let .lastMonth(hidden): result = .lastMonth(isHidden: hidden)
        case .none: result = .longTimeAgo
        }
        return Self(status: result, lastActivity: activity)
    }
}

extension TelegramMediaImage: @retroactive MellowsgramPluginSwiftBridgeValue {
    public func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        EngineMedia.image(self).pluginValue(in: scope)
    }

    public static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> TelegramMediaImage? {
        guard case let .image(image)? = EngineMedia.fromPluginValue(value, in: scope) else { return nil }
        return image
    }
}
