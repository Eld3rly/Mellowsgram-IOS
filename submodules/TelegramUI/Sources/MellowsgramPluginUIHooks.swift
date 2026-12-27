import Foundation
import UIKit
import ContextUI
import AccountContext
import CryptoKit
import ImageIO
import Postbox
import TelegramCore
import MellowsgramPlugins

private func pluginMessageKey(_ id: MessageId) -> String {
    return "\(id.peerId.toInt64()):\(id.namespace):\(id.id)"
}

func mellowsgramProjectHistory(_ entries: [MessageHistoryEntry]) -> [MessageHistoryEntry] {
    let manager = MellowsgramPluginManager.shared
    guard !entries.isEmpty, manager.hasUIHook(.historyProject) else { return entries }
    // The bridge limits arrays to 256 elements. History entries must remain
    // sorted for the list diff, so plugins can only select entries here.
    var result: [MessageHistoryEntry] = []
    for start in stride(from: 0, to: entries.count, by: 128) {
        let chunk = Array(entries[start ..< min(start + 128, entries.count)])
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
        let value = manager.applyUIHook(.historyProject, value: .array(snapshots))
        guard case let .array(items) = value else { result.append(contentsOf: chunk); continue }
        let byKey = Dictionary(chunk.map { (pluginMessageKey($0.message.id), $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var valid = true
        for item in items {
            let key: String?
            switch item {
            case let .string(value): key = value
            case let .dictionary(fields):
                if case let .string(value)? = fields["key"] { key = value } else { key = nil }
            default: key = nil
            }
            guard let key, byKey[key] != nil, seen.insert(key).inserted else { valid = false; break }
        }
        result.append(contentsOf: valid ? chunk.filter { seen.contains(pluginMessageKey($0.message.id)) } : chunk)
    }
    return result
}

func mellowsgramProjectMessage(_ message: Message, context: AccountContext) -> Message {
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
            if case let .bytes(data)? = fields["imageBytes"],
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

private final class MellowsgramPluginImageCache {
    static let shared = MellowsgramPluginImageCache()
    private let lock = NSLock()
    private let boxes = NSMapTable<MediaBox, NSCache<NSString, NSNumber>>(
        keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory
    )

    func store(_ data: Data, resource: LocalFileMediaResource, in box: MediaBox) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let cache: NSCache<NSString, NSNumber>
        if let existing = self.boxes.object(forKey: box) {
            cache = existing
        } else {
            cache = NSCache<NSString, NSNumber>()
            cache.countLimit = 256
            self.boxes.setObject(cache, forKey: box)
        }
        let key = String(resource.fileId) as NSString
        guard cache.object(forKey: key) == nil else { return }
        box.storeResourceData(resource.id, data: data)
        cache.setObject(NSNumber(value: true), forKey: key)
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
    MellowsgramPluginImageCache.shared.store(data, resource: resource, in: context.account.postbox.mediaBox)
    let representation = TelegramMediaImageRepresentation(
        dimensions: PixelDimensions(width: Int32(width.intValue), height: Int32(height.intValue)),
        resource: resource, progressiveSizes: [], immediateThumbnailData: nil
    )
    return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalFile, id: id),
        representations: [representation], immediateThumbnailData: nil,
        reference: nil, partialReference: nil, flags: [])
}

func mellowsgramPluginChatLifecycle(_ phase: String, peerId: PeerId?, threadId: Int64?) {
    let manager = MellowsgramPluginManager.shared
    guard manager.hasUIHook(.chatLifecycle) else { return }
    _ = manager.applyUIHook(.chatLifecycle, value: .dictionary([
        "phase": .string(phase),
        "peerId": peerId.map { .string(String($0.toInt64())) } ?? .null,
        "threadId": threadId.map { .string(String($0)) } ?? .null
    ]))
}

/// Keep native actions intact when a plugin changes the menu ordering or title.
func mellowsgramProjectMessageActions(_ actions: [ContextMenuItem], messageId: MessageId) -> [ContextMenuItem] {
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
