import Foundation
import SwiftSignalKit

public struct MellowsgramPluginSnapshot: Equatable {
    public let manifest: MellowsgramPluginManifest
    public let enabled: Bool
    public let error: String?
}

public struct MellowsgramPluginMenuItem {
    public let pluginId: String
    public let id: String
    public let title: String
    public let iconName: String
}

public struct MellowsgramPluginMessageSnapshot {
    public let kind: String
    public let peerId: Int64
    public let messageId: Int32
    public let namespace: Int32
    public let authorId: Int64?
    public let text: String
    public let previousText: String?
    public let timestamp: Int32
    public let incoming: Bool
    public let source: String

    public init(kind: String, peerId: Int64, messageId: Int32, namespace: Int32, authorId: Int64?, text: String, previousText: String?, timestamp: Int32, incoming: Bool, source: String) {
        self.kind = kind
        self.peerId = peerId
        self.messageId = messageId
        self.namespace = namespace
        self.authorId = authorId
        self.text = text
        self.previousText = previousText
        self.timestamp = timestamp
        self.incoming = incoming
        self.source = source
    }
}

public struct MellowsgramPluginAccount {
    public let id: Int64
    public let sourceIdentity: AnyObject
    public let messageEvents: Signal<MellowsgramPluginMessageSnapshot, NoError>
    public let sendText: (Int64, String) -> Void

    public init(id: Int64, sourceIdentity: AnyObject, messageEvents: Signal<MellowsgramPluginMessageSnapshot, NoError>, sendText: @escaping (Int64, String) -> Void) {
        self.id = id
        self.sourceIdentity = sourceIdentity
        self.messageEvents = messageEvents
        self.sendText = sendText
    }
}

public enum MellowsgramPluginNetworkDirection: String {
    case request
    case response
}

public final class MellowsgramPluginManager {
    public static let shared = MellowsgramPluginManager()

    private final class AccountConnection {
        let sourceIdentity: AnyObject
        var sendText: (Int64, String) -> Void
        let disposable: Disposable

        init(sourceIdentity: AnyObject, sendText: @escaping (Int64, String) -> Void, disposable: Disposable) {
            self.sourceIdentity = sourceIdentity
            self.sendText = sendText
            self.disposable = disposable
        }
    }

    private let lock = NSLock()
    private let storageLock = NSLock()
    private let directory: URL
    private var packages: [String: MellowsgramPluginPackage] = [:]
    private var enabledIds = Set<String>()
    private var runtimes: [String: MellowsgramPluginRuntime] = [:]
    private var accounts: [Int64: AccountConnection] = [:]
    private var menuItemsByPlugin: [String: [MellowsgramPluginMenuItem]] = [:]
    private var runtimeErrors: [String: String] = [:]
    private let snapshotsPromise = ValuePromise<[MellowsgramPluginSnapshot]>([], ignoreRepeated: false)

    public var snapshots: Signal<[MellowsgramPluginSnapshot], NoError> {
        return self.snapshotsPromise.get()
    }

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.directory = support.appendingPathComponent("Mellowsgram/Plugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: self.directory.appendingPathComponent("enabled.json")),
           let ids = try? JSONDecoder().decode([String].self, from: data) {
            self.enabledIds = Set(ids)
        }
        if let urls = try? FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: nil) {
            for url in urls where url.pathExtension.lowercased() == "plugin" {
                if let package = try? MellowsgramPluginPackage(url: url), url.deletingPathExtension().lastPathComponent == package.manifest.id {
                    self.packages[package.manifest.id] = package
                }
            }
        }
        for id in self.enabledIds {
            if let package = self.packages[id] {
                self.runtimes[id] = MellowsgramPluginRuntime(package: package, manager: self)
            }
        }
        self.publishSnapshots()
    }

    public func installed() -> [MellowsgramPluginSnapshot] {
        self.lock.lock()
        let result = self.packages.values.map { package in
            MellowsgramPluginSnapshot(manifest: package.manifest, enabled: self.enabledIds.contains(package.manifest.id), error: self.runtimeErrors[package.manifest.id])
        }.sorted { $0.manifest.name.localizedCaseInsensitiveCompare($1.manifest.name) == .orderedAscending }
        self.lock.unlock()
        return result
    }

    public func install(_ package: MellowsgramPluginPackage) throws {
        let id = package.manifest.id
        let url = self.directory.appendingPathComponent(id).appendingPathExtension("plugin")
        try package.data.write(to: url, options: .atomic)
        self.lock.lock()
        let previous = self.runtimes.removeValue(forKey: id)
        self.enabledIds.remove(id)
        self.packages[id] = package
        self.menuItemsByPlugin.removeValue(forKey: id)
        self.runtimeErrors.removeValue(forKey: id)
        self.persistEnabledLocked()
        self.lock.unlock()
        previous?.stop()
        self.publishSnapshots()
    }

    public func setEnabled(_ enabled: Bool, id: String) {
        self.lock.lock()
        guard let package = self.packages[id] else {
            self.lock.unlock()
            return
        }
        let previous = self.runtimes.removeValue(forKey: id)
        self.menuItemsByPlugin.removeValue(forKey: id)
        self.runtimeErrors.removeValue(forKey: id)
        if enabled {
            self.enabledIds.insert(id)
            self.runtimes[id] = MellowsgramPluginRuntime(package: package, manager: self)
        } else {
            self.enabledIds.remove(id)
        }
        self.persistEnabledLocked()
        self.lock.unlock()
        previous?.stop()
        self.publishSnapshots()
    }

    public func remove(id: String) {
        self.lock.lock()
        let previous = self.runtimes.removeValue(forKey: id)
        self.packages.removeValue(forKey: id)
        self.enabledIds.remove(id)
        self.menuItemsByPlugin.removeValue(forKey: id)
        self.runtimeErrors.removeValue(forKey: id)
        self.persistEnabledLocked()
        self.lock.unlock()
        previous?.stop()
        try? FileManager.default.removeItem(at: self.directory.appendingPathComponent(id).appendingPathExtension("plugin"))
        self.storageLock.lock()
        try? FileManager.default.removeItem(at: self.directory.appendingPathComponent(id).appendingPathExtension("json"))
        self.storageLock.unlock()
        self.publishSnapshots()
    }

    public func attachAccounts(_ active: [MellowsgramPluginAccount]) {
        let ids = Set(active.map(\.id))
        self.lock.lock()
        let removed = self.accounts.keys.filter { !ids.contains($0) }
        let old = removed.compactMap { self.accounts.removeValue(forKey: $0) }
        for account in active {
            if let connection = self.accounts[account.id], connection.sourceIdentity === account.sourceIdentity {
                connection.sendText = account.sendText
                continue
            }
            if let previous = self.accounts.removeValue(forKey: account.id) {
                previous.disposable.dispose()
            }
            let disposable = account.messageEvents.start(next: { [weak self] event in
                self?.deliverMessage(accountId: account.id, event: event)
            })
            self.accounts[account.id] = AccountConnection(sourceIdentity: account.sourceIdentity, sendText: account.sendText, disposable: disposable)
        }
        self.lock.unlock()
        for connection in old { connection.disposable.dispose() }
    }

    public func menuItems() -> [MellowsgramPluginMenuItem] {
        self.lock.lock()
        let result = self.menuItemsByPlugin.values.flatMap { $0 }.sorted { $0.title < $1.title }
        self.lock.unlock()
        return result
    }

    public func performMenuItem(_ item: MellowsgramPluginMenuItem, accountId: Int64, peerId: Int64, messageId: Int32) {
        self.lock.lock()
        let runtime = self.runtimes[item.pluginId]
        self.lock.unlock()
        runtime?.emit("menu.\(item.id)", payload: [
            "accountId": String(accountId), "peerId": String(peerId), "messageId": messageId
        ])
    }

    public func settingValue(pluginId: String, key: String) -> MellowsgramPluginSettingValue? {
        self.lock.lock()
        let definition = self.packages[pluginId]?.manifest.settings?.first(where: { $0.id == key })
        self.lock.unlock()
        guard let definition, let defaultValue = definition.defaultValue else { return nil }
        guard let stored = self.storageGet(pluginId: pluginId, key: "setting.\(key)") else { return defaultValue }
        switch defaultValue {
        case .boolean:
            if stored == "true" { return .boolean(true) }
            if stored == "false" { return .boolean(false) }
        case .number:
            if let value = Double(stored), value.isFinite,
               let min = definition.min, let max = definition.max, value >= min && value <= max {
                return .number(value)
            }
        }
        return defaultValue
    }

    public func setSetting(pluginId: String, key: String, value: MellowsgramPluginSettingValue) {
        self.lock.lock()
        let definition = self.packages[pluginId]?.manifest.settings?.first(where: { $0.id == key })
        self.lock.unlock()
        guard let definition else { return }
        let stored: String
        let eventValue: Any
        switch (definition.kind, value) {
        case let (.toggle, .boolean(boolean)):
            stored = boolean ? "true" : "false"
            eventValue = boolean
        case let (.slider, .number(number)):
            guard number.isFinite, let min = definition.min, let max = definition.max,
                  let step = definition.step else { return }
            let snapped = Swift.min(max, Swift.max(min, min + ((number - min) / step).rounded() * step))
            stored = String(snapped)
            eventValue = snapped
        default:
            return
        }
        guard self.storageSet(pluginId: pluginId, key: "setting.\(key)", value: stored) else {
            self.publishSnapshots()
            return
        }
        self.lock.lock()
        let runtime = self.runtimes[pluginId]
        self.lock.unlock()
        runtime?.emit("settings.changed", payload: ["key": key, "value": eventValue])
        self.publishSnapshots()
    }

    public func pressSettingButton(pluginId: String, key: String) {
        self.lock.lock()
        let button = self.packages[pluginId]?.manifest.settings?.contains(where: { $0.id == key && $0.kind == .button }) ?? false
        let runtime = self.runtimes[pluginId]
        self.lock.unlock()
        if button { runtime?.emit("settings.button", payload: ["key": key]) }
    }

    public func intercept(direction: MellowsgramPluginNetworkDirection, method: String, data: Data, completion: @escaping (Data) -> Void) {
        guard data.count <= 64 * 1024 else { completion(data); return }
        self.lock.lock()
        let active = self.runtimes.values.filter { $0.hasPermission(.mtprotoIntercept) }
        self.lock.unlock()
        func next(_ index: Int, _ current: Data) {
            guard index < active.count else { completion(current); return }
            let runtime = active[index]
            let resultLock = NSLock()
            var pending = true
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(35)) { [weak self] in
                resultLock.lock()
                let timedOut = pending
                pending = false
                resultLock.unlock()
                if timedOut {
                    self?.setEnabled(false, id: runtime.package.manifest.id)
                    next(index + 1, current)
                }
            }
            runtime.transform(direction: direction, method: method, data: current) { result in
                resultLock.lock()
                let accepted = pending
                pending = false
                resultLock.unlock()
                if accepted { next(index + 1, result ?? current) }
            }
        }
        next(0, data)
    }

    func registerMenuItem(pluginId: String, id: String, title: String, iconName: String) {
        self.lock.lock()
        guard self.enabledIds.contains(pluginId) else { self.lock.unlock(); return }
        var items = self.menuItemsByPlugin[pluginId] ?? []
        if !items.contains(where: { $0.id == id }), items.count < 20 {
            items.append(MellowsgramPluginMenuItem(pluginId: pluginId, id: id, title: title, iconName: iconName))
            self.menuItemsByPlugin[pluginId] = items
        }
        self.lock.unlock()
    }

    func reportRuntimeError(pluginId: String, message: String) {
        self.lock.lock()
        self.runtimeErrors[pluginId] = String(message.prefix(500))
        self.lock.unlock()
        self.publishSnapshots()
    }

    func sendText(accountId: Int64, peerId: Int64, text: String) {
        self.lock.lock()
        let send = self.accounts[accountId]?.sendText
        self.lock.unlock()
        guard let send, !text.isEmpty, text.count <= 4096 else { return }
        DispatchQueue.main.async { send(peerId, text) }
    }

    func storageGet(pluginId: String, key: String) -> String? {
        guard key.count <= 128 else { return nil }
        self.storageLock.lock()
        defer { self.storageLock.unlock() }
        let url = self.directory.appendingPathComponent(pluginId).appendingPathExtension("json")
        guard let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        return values[key]
    }

    @discardableResult
    func storageSet(pluginId: String, key: String, value: String) -> Bool {
        guard key.count <= 128, value.utf8.count <= 64 * 1024 else { return false }
        self.storageLock.lock()
        defer { self.storageLock.unlock() }
        let url = self.directory.appendingPathComponent(pluginId).appendingPathExtension("json")
        let values = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        var updated = values
        updated[key] = value
        guard let data = try? JSONEncoder().encode(updated), data.count <= 256 * 1024 else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func deliverMessage(accountId: Int64, event: MellowsgramPluginMessageSnapshot) {
        self.lock.lock()
        let active = self.runtimes.values.filter { $0.hasPermission(.messagesRead) }
        self.lock.unlock()
        let payload: [String: Any] = [
            "accountId": String(accountId),
            "peerId": String(event.peerId),
            "messageId": event.messageId,
            "namespace": event.namespace,
            "authorId": event.authorId.map { String($0) as Any } ?? NSNull(),
            "text": event.text,
            "previousText": event.previousText.map { $0 as Any } ?? NSNull(),
            "timestamp": event.timestamp,
            "incoming": event.incoming,
            "source": event.source
        ]
        for runtime in active { runtime.emit("message.\(event.kind)", payload: payload) }
    }

    private func persistEnabledLocked() {
        if let data = try? JSONEncoder().encode(self.enabledIds.sorted()) {
            try? data.write(to: self.directory.appendingPathComponent("enabled.json"), options: .atomic)
        }
    }

    private func publishSnapshots() {
        self.snapshotsPromise.set(self.installed())
    }
}
