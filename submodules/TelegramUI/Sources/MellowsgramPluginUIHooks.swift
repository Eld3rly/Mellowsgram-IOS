import Foundation
import UIKit
import ContextUI
import AccountContext
import CryptoKit
import ImageIO
import TelegramCore
import MellowsgramPlugins

private func pluginMessageKey(_ id: EngineMessage.Id) -> String {
    return "\(id.peerId.toInt64()):\(id.namespace):\(id.id)"
}

// A namespace outside Telegram's message namespaces keeps these rows local to
// the presentation layer. The context menu rejects negative namespaces.
private let pluginHistoryNamespace: Int32 = -1_000_217

private func pluginDigest(_ value: String) -> [UInt8] {
    return Array(SHA256.hash(data: Data(value.utf8)))
}

private func pluginUInt32(_ bytes: ArraySlice<UInt8>) -> UInt32 {
    return bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
}

private struct PluginHistoryItem {
    let owner: String
    let localId: String
    let text: String
    let timestamp: Int32
    let incoming: Bool
    let separator: Bool
    let authorId: String?
    let mediaToken: String?

    var key: String { self.owner + ":" + self.localId }

    init?(_ fields: [String: MellowsgramPluginNativeValue]) {
        guard case let .string(owner)? = fields["$pluginId"],
              case let .string(localId)? = fields["localId"],
              localId.range(of: #"\A[A-Za-z0-9._-]{1,80}\z"#, options: .regularExpression) != nil,
              case let .string(text)? = fields["text"], text.count <= 16_384,
              case let .number(timestamp)? = fields["timestamp"], timestamp.isFinite,
              timestamp >= 0, timestamp <= Double(Int32.max), timestamp.rounded() == timestamp else { return nil }
        self.owner = owner
        self.localId = localId
        self.text = text
        self.timestamp = Int32(timestamp)
        if case let .boolean(value)? = fields["incoming"] { self.incoming = value } else { self.incoming = true }
        if case let .string(kind)? = fields["kind"] {
            guard kind == "message" || kind == "separator" else { return nil }
            self.separator = kind == "separator"
        } else { self.separator = false }
        if case let .string(id)? = fields["authorId"] { self.authorId = id } else { self.authorId = nil }
        if case let .string(token)? = fields["localMedia"], !self.separator { self.mediaToken = token } else { self.mediaToken = nil }
    }
}

func mellowsgramProjectHistory(_ view: EngineRawMessageHistoryView, peerId: EnginePeer.Id?,
                               threadId: Int64?, allowLocal: Bool) -> [EngineRawMessageHistoryEntry] {
    let entries = view.entries
    let manager = MellowsgramPluginManager.shared
    guard manager.hasUIHook(.historyProject) else { return entries }
    var result: [EngineRawMessageHistoryEntry] = []
    var localItems: [String: PluginHistoryItem] = [:]
    // Process bounded chunks while retaining the original order of real rows.
    let starts = entries.isEmpty ? [0] : Array(stride(from: 0, to: entries.count, by: 128))
    for start in starts {
        let chunk = Array(entries[start ..< min(start + 128, entries.count)])
        let nextStart = start + 128
        let context: MellowsgramPluginNativeValue = .dictionary([
            "peerId": peerId.map { .string(String($0.toInt64())) } ?? .null,
            "threadId": threadId.map { .string(String($0)) } ?? .null,
            "localFrom": start > 0 ? .number(Double(entries[start].message.timestamp)) : .null,
            "localUntil": nextStart < entries.count ? .number(Double(entries[nextStart].message.timestamp)) : .null
        ])
        let snapshots: [MellowsgramPluginNativeValue] = chunk.map { entry in
            let message = entry.message
            return .dictionary([
                "key": .string(pluginMessageKey(message.id)),
                "text": .string(message.text),
                "timestamp": .number(Double(message.timestamp)),
                "authorId": message.author.map { .string(String($0.id.toInt64())) } ?? .null,
                "incoming": .boolean(message.flags.contains(.Incoming))
            ])
        }
        let value = manager.applyUIHook(.historyProject, value: .array(snapshots), context: context)
        guard case let .array(items) = value else { result.append(contentsOf: chunk); continue }
        let keys = Set(chunk.map { pluginMessageKey($0.message.id) })
        var seen = Set<String>()
        var additions: [String: PluginHistoryItem] = [:]
        var valid = true
        for item in items {
            if case let .dictionary(fields) = item, fields["localId"] != nil {
                guard let local = PluginHistoryItem(fields) else { valid = false; break }
                additions[local.key] = local
                continue
            }
            let key: String?
            switch item {
            case let .string(value): key = value
            case let .dictionary(fields):
                if case let .string(value)? = fields["key"] { key = value } else { key = nil }
            default: key = nil
            }
            guard let key, keys.contains(key), seen.insert(key).inserted else { valid = false; break }
        }
        if valid {
            result.append(contentsOf: chunk.filter { seen.contains(pluginMessageKey($0.message.id)) })
            for (key, item) in additions { localItems[key] = item }
        } else {
            result.append(contentsOf: chunk)
        }
    }
    guard allowLocal, !view.isLoading, let peerId else { return result }
    // Never insert into unloaded portions of history. A fully loaded end may
    // contain local notes before the first or after the last server message.
    let oldest = entries.map { $0.message.timestamp }.min()
    let newest = entries.map { $0.message.timestamp }.max()
    let earlierLimited = view.holeEarlier || view.earlierId != nil
    let laterLimited = view.holeLater || view.laterId != nil
    var usedStableIds = Set(entries.map { $0.message.stableId })
    var usedIds = Set<Int32>()
    for item in localItems.values.sorted(by: { $0.key < $1.key }) {
        if let oldest, earlierLimited && item.timestamp < oldest { continue }
        if let newest, laterLimited && item.timestamp > newest { continue }
        if entries.isEmpty && (earlierLimited || laterLimited) { continue }
        let digest = pluginDigest("\(peerId.toInt64()):\(threadId.map(String.init) ?? "-"):\(item.key)")
        var id = -Int32((pluginUInt32(digest[0..<4]) & 0x7fff_fffe) + 1)
        while !usedIds.insert(id).inserted { id = id == -1 ? -2 : id + 1 }
        var stableId = pluginUInt32(digest[4..<8]) | 0x8000_0000
        while !usedStableIds.insert(stableId).inserted {
            stableId = stableId == UInt32.max ? 0x8000_0000 : stableId + 1
        }
        var media = item.mediaToken.flatMap { token in
            manager.localMedia(token: token, pluginId: item.owner).flatMap(pluginLocalMediaValue)
        }.map { [$0._asMedia()] } ?? []
        if item.separator {
            media = [EngineMedia.action(TelegramMediaAction(action: .customText(text: item.text, entities: [], additionalAttributes: nil)))._asMedia()]
        }
        let author = item.authorId.flatMap { id in
            entries.lazy.compactMap { entry in
                if let author = entry.message.author, String(author.id.toInt64()) == id { return author }
                for (peerId, peer) in entry.message.peers where String(peerId.toInt64()) == id { return peer }
                return nil
            }.first
        }
        let version = pluginUInt32(pluginDigest("\(item.timestamp):\(item.incoming):\(item.separator):\(item.authorId ?? ""):\(item.text):\(item.mediaToken ?? "")")[0..<4])
        let message = EngineRawMessage(stableId: stableId, stableVersion: version,
            id: EngineMessage.Id(peerId: peerId, namespace: pluginHistoryNamespace, id: id),
            globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: threadId,
            timestamp: item.timestamp, flags: item.incoming ? [.Incoming] : [],
            tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: nil,
            author: author, text: item.separator ? "" : item.text, attributes: [], media: media, peers: author.map { .init([$0.id: $0]) } ?? .init(),
            associatedMessages: .init(), associatedMessageIds: [], associatedMedia: [:],
            associatedThreadInfo: nil, associatedStories: [:])
        result.append(EngineRawMessageHistoryEntry(message: message, isRead: true, location: nil,
            monthLocation: nil, attributes: EngineRawMutableMessageHistoryEntryAttributes(authorIsContact: false)))
    }
    return result.sorted { $0.index < $1.index }
}

func mellowsgramProjectMessage(_ message: EngineRawMessage, context: AccountContext) -> EngineRawMessage {
    let manager = MellowsgramPluginManager.shared
    guard manager.hasUIHook(.messageRender) || manager.hasUIHook(.mediaResolve) else { return message }
    var result = message
    if manager.hasUIHook(.messageRender) {
        let scope = MellowsgramPluginSwiftObjectScope()
        defer { scope.close() }
        let original = EngineMessage(result).pluginValue(in: scope)
        let value = manager.applyUIHook(.messageRender, value: original)
        if let updated = EngineMessage.fromPluginValue(value, in: scope), updated.id == result.id {
            // The history list is sorted by the original timestamp. A UI
            // projection must keep that index stable for list diffing.
            result = updated._asMessage().withUpdatedTimestamp(message.timestamp)
        }
    }
    if manager.hasUIHook(.mediaResolve) {
        let scope = MellowsgramPluginSwiftObjectScope()
        defer { scope.close() }
        let media = EngineMessage(result).engineMedia.map { $0.pluginValue(in: scope) }
        let original: MellowsgramPluginNativeValue = .dictionary([
            "messageKey": .string(pluginMessageKey(result.id)), "media": .array(media)
        ])
        let value = manager.applyUIHook(.mediaResolve, value: original)
        if case let .dictionary(fields) = value {
            if case let .string(token)? = fields["localMedia"], case let .string(owner)? = fields["$mediaOwner"],
               let local = manager.localMedia(token: token, pluginId: owner), let media = pluginLocalMediaValue(local) {
                result = result.withUpdatedMedia([media._asMedia()])
            } else if case let .bytes(data)? = fields["imageBytes"],
               let image = mellowsgramPluginLocalImage(data, context: context) {
                result = result.withUpdatedMedia([image])
            } else if case let .array(items)? = fields["media"] {
                let decoded = items.compactMap { EngineMedia.fromPluginValue($0, in: scope) }
                if decoded.count == items.count {
                    result = result.withUpdatedMedia(decoded.map { $0._asMedia() })
                }
            }
        }
    }
    return result
}

private func pluginLocalMediaValue(_ local: MellowsgramPluginLocalMedia) -> EngineMedia? {
    let digest = pluginDigest(local.token)
    let id = Int64(bitPattern: digest.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) })
    let resource = LocalFileReferenceMediaResource(localFilePath: local.fileURL.path, randomId: id, size: local.size)
    if local.kind == "photo", let width = local.width, let height = local.height {
        let representation = TelegramMediaImageRepresentation(dimensions: PixelDimensions(width: Int32(width), height: Int32(height)),
            resource: resource, progressiveSizes: [], immediateThumbnailData: nil)
        return .image(TelegramMediaImage(imageId: EngineMedia.Id(namespace: Namespaces.Media.LocalImage, id: id),
            representations: [representation], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: []))
    }
    var attributes: [TelegramMediaFileAttribute] = [.FileName(fileName: local.name)]
    if local.kind == "video" || local.kind == "videoNote" {
        guard let width = local.width, let height = local.height, let duration = local.duration else { return nil }
        attributes.append(.Video(duration: duration, size: PixelDimensions(width: Int32(width), height: Int32(height)),
            flags: local.kind == "videoNote" ? [.instantRoundVideo] : [], preloadSize: nil, coverTime: nil, videoCodec: nil))
    } else if local.kind == "voice", let duration = local.duration {
        attributes.append(.Audio(isVoice: true, duration: Int(duration.rounded(.up)), title: nil, performer: nil, waveform: nil))
    }
    var previews: [TelegramMediaImageRepresentation] = []
    if let url = local.previewURL, let width = local.width, let height = local.height {
        let scale = min(1.0, 640.0 / Double(max(width, height)))
        let previewId = Int64(bitPattern: digest.dropFirst(8).prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) })
        previews.append(TelegramMediaImageRepresentation(
            dimensions: PixelDimensions(width: max(1, Int32(Double(width) * scale)), height: max(1, Int32(Double(height) * scale))),
            resource: LocalFileReferenceMediaResource(localFilePath: url.path, randomId: previewId),
            progressiveSizes: [], immediateThumbnailData: nil))
    }
    return .file(TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id),
        partialReference: nil, resource: resource, previewRepresentations: previews, videoThumbnails: [],
        immediateThumbnailData: nil, mimeType: local.mimeType, size: local.size,
        attributes: attributes, alternativeRepresentations: []))
}

private final class MellowsgramPluginImageCache {
    static let shared = MellowsgramPluginImageCache()
    private let lock = NSLock()
    private let entries: NSCache<NSString, NSNumber> = {
        let cache = NSCache<NSString, NSNumber>()
        cache.countLimit = 256
        return cache
    }()

    func store(_ data: Data, resource: LocalFileMediaResource, context: AccountContext) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = "\(context.account.peerId.toInt64()):\(resource.fileId)" as NSString
        guard self.entries.object(forKey: key) == nil else { return }
        context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data)
        self.entries.setObject(NSNumber(value: true), forKey: key)
    }
}

/// Accept bounded image data supplied by a plugin, without exposing file paths.
private func mellowsgramPluginLocalImage(_ data: Data, context: AccountContext) -> TelegramMediaImage? {
    guard !data.isEmpty, data.count <= 64 * 1024,
          let source = CGImageSourceCreateWithData(data as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
          let width = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
          let height = properties[kCGImagePropertyPixelHeight as String] as? NSNumber,
          (1...4096).contains(width.intValue), (1...4096).contains(height.intValue),
          width.intValue * height.intValue <= 16_777_216 else { return nil }
    let digest = SHA256.hash(data: data)
    let bits = digest.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    let id = Int64(bitPattern: bits)
    let resource = LocalFileMediaResource(fileId: id, size: Int64(data.count))
    MellowsgramPluginImageCache.shared.store(data, resource: resource, context: context)
    let representation = TelegramMediaImageRepresentation(
        dimensions: PixelDimensions(width: Int32(width.intValue), height: Int32(height.intValue)),
        resource: resource, progressiveSizes: [], immediateThumbnailData: nil
    )
    return TelegramMediaImage(imageId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id),
        representations: [representation], immediateThumbnailData: nil,
        reference: nil, partialReference: nil, flags: [])
}

func mellowsgramPluginChatLifecycle(_ phase: String, peerId: EnginePeer.Id?, threadId: Int64?) {
    let manager = MellowsgramPluginManager.shared
    guard manager.hasUIHook(.chatLifecycle) else { return }
    _ = manager.applyUIHook(.chatLifecycle, value: .dictionary([
        "phase": .string(phase),
        "peerId": peerId.map { .string(String($0.toInt64())) } ?? .null,
        "threadId": threadId.map { .string(String($0)) } ?? .null
    ]))
}

/// Keep native actions intact when a plugin changes the menu ordering or title.
func mellowsgramProjectMessageActions(_ actions: [ContextMenuItem], messageId: EngineMessage.Id) -> [ContextMenuItem] {
    let manager = MellowsgramPluginManager.shared
    guard manager.hasUIHook(.messageActions) else { return actions }
    let snapshots: [MellowsgramPluginNativeValue] = actions.enumerated().map { index, item in
        let title: String
        switch item {
        case let .action(action): title = action.text
        case .separator: title = ""
        case .custom: title = ""
        }
        return .dictionary(["id": .string("native:\(index)"), "title": .string(title)])
    }
    let value = manager.applyUIHook(.messageActions, value: .array(snapshots))
    guard case let .array(items) = value else { return actions }
    var result: [ContextMenuItem] = []
    var seen = Set<String>()
    for item in items {
        guard case let .dictionary(fields) = item, case let .string(id)? = fields["id"],
              seen.insert(id).inserted else { return actions }
        let title: String?
        if case let .string(text)? = fields["title"], !text.isEmpty, text.count <= 128 { title = text } else { title = nil }
        if id.hasPrefix("native:"), let index = Int(id.dropFirst(7)), actions.indices.contains(index) {
            let original = actions[index]
            if case let .action(action) = original, let title, title != action.text {
                result.append(.action(ContextMenuActionItem(
                    id: action.id, text: title, entities: [], entityFiles: [:],
                    enableEntityAnimations: action.enableEntityAnimations, textColor: action.textColor,
                    textLayout: action.textLayout, customTextInsets: action.customTextInsets, textFont: action.textFont,
                    parseMarkdown: false, badge: action.badge, icon: action.icon,
                    additionalLeftIcon: action.additionalLeftIcon, iconSource: action.iconSource,
                    iconPosition: action.iconPosition, animationName: action.animationName,
                    iconAnimation: action.iconAnimation, textIcon: action.textIcon, textLinkAction: action.textLinkAction,
                    action: action.action, longPressAction: action.longPressAction,
                    accessibilityIsSelected: action.accessibilityIsSelected
                )))
            } else {
                result.append(original)
            }
        } else if id.hasPrefix("plugin:"), id.count > 7, id.count <= 128, let title {
            let key = pluginMessageKey(messageId)
            let icon: String
            if case let .string(name)? = fields["icon"], name.count <= 80 { icon = name } else { icon = "puzzlepiece.extension" }
            result.append(.action(ContextMenuActionItem(text: title, icon: { _ in
                UIImage(systemName: icon) ?? UIImage(systemName: "puzzlepiece.extension")
            }, action: { _, dismiss in
                manager.emitMessageAction(id: id, messageKey: key)
                dismiss(.default)
            })))
        } else {
            return actions
        }
    }
    return result
}
