import Foundation
import SwiftSignalKit

public struct MellowsgramPluginSnapshot: Equatable {
    public let manifest: MellowsgramPluginManifest
    public let enabled: Bool
    public let error: String?
    public let runtimeActive: Bool
    public let fullAccessEnabled: Bool
    public let suspected: Bool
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
    private let localMediaStore: MellowsgramPluginLocalMediaStore
    private var packages: [String: MellowsgramPluginPackage] = [:]
    private var enabledIds = Set<String>()
    private var fullAccessIds = Set<String>()
    private var runtimes: [String: MellowsgramPluginRuntime] = [:]
    private var accounts: [Int64: AccountConnection] = [:]
    private var menuItemsByPlugin: [String: [MellowsgramPluginMenuItem]] = [:]
    private var runtimeErrors: [String: String] = [:]
    private var swiftHookCatalog: [MellowsgramPluginHookDescriptor] = []
    private var objectProviderOwner: ObjectIdentifier?
    private var objectProvider: ((String, [String: String]) -> MellowsgramPluginProvidedObject?)?
    private let snapshotsPromise = ValuePromise<[MellowsgramPluginSnapshot]>([], ignoreRepeated: false)
    private let uiHooksChangedPromise = ValuePromise<Int>(0, ignoreRepeated: false)

    public var uiHooksChanged: Signal<Int, NoError> {
        return self.uiHooksChangedPromise.get()
    }
    private let safetyPromise: ValuePromise<MellowsgramPluginSafetyState>
    let safetyCoordinator: MellowsgramPluginSafetyCoordinator
    let nativeBroker = MellowsgramPluginNativeBroker()
    let hookRegistry = MellowsgramPluginHookRegistry.shared

    public typealias UIHandler = (MellowsgramPluginUIRequest, @escaping (Any) -> Void) -> Void
    private var uiHandler: UIHandler?
    private var uiCancelHandler: ((String) -> Void)?
    private var pendingUI: [String: [String: (Any) -> Void]] = [:]

    public var snapshots: Signal<[MellowsgramPluginSnapshot], NoError> {
        return self.snapshotsPromise.get()
    }

    public var safety: Signal<MellowsgramPluginSafetyState, NoError> {
        return self.safetyPromise.get()
    }

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.directory = support.appendingPathComponent("Mellowsgram/Plugins", isDirectory: true)
        self.localMediaStore = MellowsgramPluginLocalMediaStore(directory: support.appendingPathComponent("Mellowsgram/Plugins", isDirectory: true))
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: self.directory.appendingPathComponent("enabled.json")),
           let ids = try? JSONDecoder().decode([String].self, from: data) {
            self.enabledIds = Set(ids)
        }
        if let data = try? Data(contentsOf: self.directory.appendingPathComponent("full-access.json")),
           let ids = try? JSONDecoder().decode([String].self, from: data) {
            self.fullAccessIds = Set(ids)
        }
        if let urls = try? FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: nil) {
            for url in urls where url.pathExtension.lowercased() == "plugin" {
                if let package = try? MellowsgramPluginPackage(url: url), url.deletingPathExtension().lastPathComponent == package.manifest.id {
                    self.packages[package.manifest.id] = package
                }
            }
        }
        self.safetyCoordinator = MellowsgramPluginSafetyCoordinator(directory: self.directory, hasEnabledPlugins: !self.enabledIds.isEmpty)
        self.safetyPromise = ValuePromise(self.safetyCoordinator.current, ignoreRepeated: false)
        for id in self.enabledIds where !self.safetyCoordinator.current.safeModeEnabled {
            if let package = self.packages[id] {
                self.runtimes[id] = MellowsgramPluginRuntime(package: package, manager: self)
            }
        }
        self.publishSnapshots()
    }

    public func installed() -> [MellowsgramPluginSnapshot] {
        self.lock.lock()
        let result = self.packages.values.map { package in
            let id = package.manifest.id
            return MellowsgramPluginSnapshot(manifest: package.manifest, enabled: self.enabledIds.contains(id), error: self.runtimeErrors[id], runtimeActive: self.runtimes[id] != nil, fullAccessEnabled: self.fullAccessIds.contains(id), suspected: self.safetyCoordinator.current.suspectedPluginId == id)
        }.sorted { (lhs: MellowsgramPluginSnapshot, rhs: MellowsgramPluginSnapshot) in
            lhs.manifest.name.localizedCaseInsensitiveCompare(rhs.manifest.name) == .orderedAscending
        }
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
        self.fullAccessIds.remove(id)
        self.packages[id] = package
        self.menuItemsByPlugin.removeValue(forKey: id)
        self.runtimeErrors.removeValue(forKey: id)
        self.persistEnabledLocked()
        self.persistFullAccessLocked()
        self.lock.unlock()
        previous?.stop()
        self.cancelUI(pluginId: id)
        self.nativeBroker.releaseAll(pluginId: id)
        self.publishSnapshots()
    }

    public func setEnabled(_ enabled: Bool, id: String) {
        self.lock.lock()
        guard self.packages[id] != nil else {
            self.lock.unlock()
            return
        }
        let previous = self.runtimes.removeValue(forKey: id)
        self.menuItemsByPlugin.removeValue(forKey: id)
        self.runtimeErrors.removeValue(forKey: id)
        if enabled {
            self.enabledIds.insert(id)
        } else {
            self.enabledIds.remove(id)
        }
        self.persistEnabledLocked()
        self.lock.unlock()
        previous?.stop()
        self.cancelUI(pluginId: id)
        self.nativeBroker.releaseAll(pluginId: id)
        if enabled {
            self.lock.lock()
            if self.enabledIds.contains(id), self.runtimes[id] == nil,
               !self.safetyCoordinator.current.safeModeEnabled, let package = self.packages[id] {
                self.runtimes[id] = MellowsgramPluginRuntime(package: package, manager: self)
            }
            self.lock.unlock()
        }
        self.publishSnapshots()
    }

    public func setFullAccess(_ enabled: Bool, id: String) {
        self.lock.lock()
        guard let package = self.packages[id], package.manifest.permissions.contains(.nativeFullAccess) else {
            self.lock.unlock()
            return
        }
        if enabled {
            self.fullAccessIds.insert(id)
        } else {
            self.fullAccessIds.remove(id)
        }
        self.persistFullAccessLocked()
        let restart = self.enabledIds.contains(id)
        self.lock.unlock()
        if restart {
            self.setEnabled(true, id: id)
        } else if !enabled {
            self.removeHooks(pluginId: id)
            self.nativeBroker.releaseAll(pluginId: id)
        }
        self.publishSnapshots()
    }

    public func setSafeMode(_ enabled: Bool) {
        let current = self.safetyCoordinator.current.safeModeEnabled
        guard current != enabled else { return }
        self.safetyCoordinator.setSafeMode(enabled)
        self.lock.lock()
        let oldRuntimes = Array(self.runtimes.values)
        self.runtimes.removeAll()
        self.menuItemsByPlugin.removeAll()
        self.lock.unlock()
        for runtime in oldRuntimes { runtime.stop() }
        for runtime in oldRuntimes { self.nativeBroker.releaseAll(pluginId: runtime.package.manifest.id) }
        for runtime in oldRuntimes { self.cancelUI(pluginId: runtime.package.manifest.id) }
        if !enabled {
            self.lock.lock()
            for id in self.enabledIds {
                if let package = self.packages[id] {
                    self.runtimes[id] = MellowsgramPluginRuntime(package: package, manager: self)
                }
            }
            self.lock.unlock()
        }
        self.safetyPromise.set(self.safetyCoordinator.current)
        self.publishSnapshots()
    }

    public func safeModeState() -> MellowsgramPluginSafetyState {
        return self.safetyCoordinator.current
    }

    public func consumePendingIncident() -> MellowsgramPluginSafetyState? {
        let incident = self.safetyCoordinator.consumePendingIncident()
        if incident != nil { self.safetyPromise.set(self.safetyCoordinator.current) }
        return incident
    }

    public func permissionAllowed(pluginId: String, permission: MellowsgramPluginPermission) -> Bool {
        self.lock.lock()
        guard let manifest = self.packages[pluginId]?.manifest else {
            self.lock.unlock()
            return false
        }
        let fullAccess = manifest.permissions.contains(.nativeFullAccess) && self.fullAccessIds.contains(pluginId)
        let declared = manifest.permissions.contains(permission)
        self.lock.unlock()
        if permission == .nativeFullAccess { return fullAccess }
        if declared { return true }
        return fullAccess && (permission == .hooksMethods || permission == .nativeReflection)
    }

    public var experimentalSwiftHooksEnabled: Bool {
        self.hookRegistry.experimentalSwiftHooksEnabled
    }

    public func setExperimentalSwiftHooksEnabled(_ enabled: Bool) {
        self.hookRegistry.setExperimentalSwiftHooksEnabled(enabled)
        self.publishSnapshots()
    }

    public func setSwiftHookCatalog(_ entries: [MellowsgramPluginHookDescriptor]) {
        self.lock.lock()
        self.swiftHookCatalog = entries
        self.lock.unlock()
    }

    func hookCatalog(query: String, offset: Int, limit: Int) -> [[String: Any]] {
        self.lock.lock()
        let entries = self.swiftHookCatalog
        self.lock.unlock()
        let filtered = query.isEmpty ? entries : entries.filter {
            $0.className.localizedCaseInsensitiveContains(query) || $0.selector.localizedCaseInsensitiveContains(query)
        }
        return filtered.dropFirst(max(0, offset)).prefix(max(0, min(limit, 200))).map(\.json)
    }

    func swiftHookDescriptor(className: String, selector: String) -> MellowsgramPluginHookDescriptor? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.swiftHookCatalog.first { $0.className == className && $0.selector == selector }
    }

    /// Providers run on the main queue. The owner is identified without
    /// retaining the view controller that supplies the objects.
    public func setObjectProvider(owner: AnyObject, provider: @escaping (String, [String: String]) -> MellowsgramPluginProvidedObject?) {
        self.lock.lock()
        self.objectProviderOwner = ObjectIdentifier(owner)
        self.objectProvider = provider
        self.lock.unlock()
    }

    public func clearObjectProvider(owner: AnyObject) {
        self.lock.lock()
        if self.objectProviderOwner == ObjectIdentifier(owner) {
            self.objectProviderOwner = nil
            self.objectProvider = nil
        }
        self.lock.unlock()
    }

    func requestObject(pluginId: String, kind: String, options: [String: String], completion: @escaping ([String: Any]) -> Void) {
        guard self.permissionAllowed(pluginId: pluginId, permission: .nativeFullAccess),
              kind != "message" || self.permissionAllowed(pluginId: pluginId, permission: .messagesRead) else {
            completion(["error": "Native object permission denied"])
            return
        }
        DispatchQueue.main.async {
            self.lock.lock()
            let provider = self.objectProvider
            self.lock.unlock()
            guard self.permissionAllowed(pluginId: pluginId, permission: .nativeFullAccess),
                  let provided = provider?(kind, options) else {
                completion(["error": "Object is not available"])
                return
            }
            do {
                let handle = try self.nativeBroker.registerScoped(pluginId: pluginId, object: provided.object, className: provided.className, methods: provided.methods)
                completion(["handle": handle, "className": provided.className])
            } catch {
                completion(["error": error.localizedDescription])
            }
        }
    }

    func beginExecution(pluginId: String, hookClass: String? = nil, hookSelector: String? = nil, phase: String) -> String? {
        self.lock.lock()
        let package = self.packages[pluginId]
        self.lock.unlock()
        guard let package else { return nil }
        return self.safetyCoordinator.begin(pluginId: pluginId, pluginVersion: package.manifest.version, hookClass: hookClass, hookSelector: hookSelector, phase: phase)
    }

    func endExecution(_ executionId: String?) {
        if let executionId { self.safetyCoordinator.end(executionId: executionId) }
    }

    @discardableResult
    func registerHook(pluginId: String, className: String, selector: String, phase: MellowsgramPluginHookPhase, handler: @escaping MellowsgramPluginHookRegistry.Handler) -> String? {
        guard self.permissionAllowed(pluginId: pluginId, permission: .hooksMethods), !self.safetyCoordinator.current.safeModeEnabled else { return nil }
        let token = self.hookRegistry.register(pluginId: pluginId, className: className, selector: selector, phase: phase, handler: handler)
        if className == MellowsgramPluginUIHook.className {
            self.uiHooksChangedPromise.set(0)
        }
        return token
    }

    func removeHook(token: String) {
        self.hookRegistry.remove(token)
        self.uiHooksChangedPromise.set(0)
    }

    func removeHooks(pluginId: String) {
        self.hookRegistry.removeAll(pluginId: pluginId)
        self.uiHooksChangedPromise.set(0)
    }

    public func requestHistoryProjectionRefresh() {
        self.uiHooksChangedPromise.set(0)
    }

    public func localMedia(token: String, pluginId: String) -> MellowsgramPluginLocalMedia? {
        guard self.permissionAllowed(pluginId: pluginId, permission: .localMedia) else { return nil }
        return self.localMediaStore.resolve(token: token, pluginId: pluginId)
    }

    private func localMediaRuntimeActive(pluginId: String) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.runtimes[pluginId] != nil && self.enabledIds.contains(pluginId)
    }

    private func checkLocalMediaImport(_ result: [String: Any], pluginId: String) throws -> [String: Any] {
        guard self.localMediaRuntimeActive(pluginId: pluginId) else {
            if let token = result["token"] as? String { _ = self.localMediaStore.remove(token: token, pluginId: pluginId) }
            throw CocoaError(.userCancelled)
        }
        self.requestHistoryProjectionRefresh()
        return result
    }

    func importLocalMedia(_ url: URL, kind: String, pluginId: String) async throws -> [String: Any] {
        guard self.permissionAllowed(pluginId: pluginId, permission: .localMedia) else { throw CocoaError(.userCancelled) }
        let result = try await self.localMediaStore.importFile(url, kind: kind, pluginId: pluginId)
        return try self.checkLocalMediaImport(result, pluginId: pluginId)
    }

    func beginLocalMedia(kind: String, name: String, pluginId: String) -> String? {
        guard self.permissionAllowed(pluginId: pluginId, permission: .localMedia) else { return nil }
        return self.localMediaStore.begin(pluginId: pluginId, kind: kind, name: name)
    }

    func appendLocalMedia(token: String, base64: String, pluginId: String) -> Bool {
        guard self.permissionAllowed(pluginId: pluginId, permission: .localMedia) else { return false }
        return self.localMediaStore.append(token: token, pluginId: pluginId, base64: base64)
    }

    func finishLocalMedia(token: String, pluginId: String) async throws -> [String: Any] {
        guard self.permissionAllowed(pluginId: pluginId, permission: .localMedia) else { throw CocoaError(.userCancelled) }
        let result = try await self.localMediaStore.finish(token: token, pluginId: pluginId)
        return try self.checkLocalMediaImport(result, pluginId: pluginId)
    }

    func cancelLocalMedia(token: String, pluginId: String) -> Bool {
        return self.localMediaStore.cancel(token: token, pluginId: pluginId)
    }

    func cancelStagedLocalMedia(pluginId: String) {
        self.localMediaStore.cancelStaged(pluginId: pluginId)
    }

    func listLocalMedia(pluginId: String) -> [[String: Any]] {
        guard self.permissionAllowed(pluginId: pluginId, permission: .localMedia) else { return [] }
        return self.localMediaStore.list(pluginId: pluginId)
    }

    func removeLocalMedia(token: String, pluginId: String) -> Bool {
        guard self.permissionAllowed(pluginId: pluginId, permission: .localMedia) else { return false }
        let removed = self.localMediaStore.remove(token: token, pluginId: pluginId)
        if removed { self.requestHistoryProjectionRefresh() }
        return removed
    }

    public func hasUIHook(_ hook: MellowsgramPluginUIHook) -> Bool {
        return !self.safetyCoordinator.current.safeModeEnabled
            && self.hookRegistry.hasHooks(className: MellowsgramPluginUIHook.className, selector: hook.selector)
    }

    /// The caller validates the returned value against its presentation model.
    public func applyUIHook(_ hook: MellowsgramPluginUIHook, value: MellowsgramPluginNativeValue,
                            context: MellowsgramPluginNativeValue? = nil) -> MellowsgramPluginNativeValue {
        guard self.hasUIHook(hook) else { return value }
        let arguments = context.map { [value, $0] } ?? [value]
        return self.invokeHook(className: MellowsgramPluginUIHook.className, selector: hook.selector, arguments: arguments) { $0.first } ?? value
    }

    /// Stable Swift hook points call this wrapper instead of exposing arbitrary
    /// runtime memory to JavaScript. Objective-C adapters may use the same
    /// entry point after they have validated their selector and arguments.
    public func invokeHook(className: String, selector: String, arguments: [MellowsgramPluginNativeValue], original: ([MellowsgramPluginNativeValue]) -> MellowsgramPluginNativeValue?) -> MellowsgramPluginNativeValue? {
        guard !self.safetyCoordinator.current.safeModeEnabled else { return original(arguments) }
        return self.hookRegistry.invoke(className: className, selector: selector, arguments: arguments, original: original)
    }

    func presentUI(_ request: MellowsgramPluginUIRequest, completion: @escaping (Any) -> Void) {
        self.lock.lock()
        let handler = self.uiHandler
        let finish: (Any) -> Void = { [weak self] value in
            guard let self else { return }
            self.lock.lock()
            let pending = self.pendingUI[request.pluginId]?.removeValue(forKey: request.id)
            self.lock.unlock()
            guard pending != nil else { return }
            completion(value)
        }
        self.pendingUI[request.pluginId, default: [:]][request.id] = finish
        self.lock.unlock()
        guard let handler else {
            finish(["cancelled": true, "error": "No UI presenter is available"])
            return
        }
        DispatchQueue.main.async {
            self.lock.lock()
            let pending = self.pendingUI[request.pluginId]?[request.id] != nil
            self.lock.unlock()
            guard pending else { return }
            handler(request, finish)
        }
    }

    private func cancelUI(pluginId: String) {
        self.lock.lock()
        let completions = self.pendingUI[pluginId].map { Array($0) } ?? []
        let cancelHandler = self.uiCancelHandler
        self.lock.unlock()
        for (id, completion) in completions {
            completion(["cancelled": true])
            if let cancelHandler { DispatchQueue.main.async { cancelHandler(id) } }
        }
    }

    public func setUIHandler(_ handler: UIHandler?) {
        self.lock.lock()
        self.uiHandler = handler
        self.lock.unlock()
    }

    public func setUICancelHandler(_ handler: ((String) -> Void)?) {
        self.lock.lock()
        self.uiCancelHandler = handler
        self.lock.unlock()
    }

    public func remove(id: String) {
        self.lock.lock()
        let previous = self.runtimes.removeValue(forKey: id)
        self.packages.removeValue(forKey: id)
        self.enabledIds.remove(id)
        self.fullAccessIds.remove(id)
        self.menuItemsByPlugin.removeValue(forKey: id)
        self.runtimeErrors.removeValue(forKey: id)
        self.persistEnabledLocked()
        self.persistFullAccessLocked()
        self.lock.unlock()
        previous?.stop()
        self.cancelUI(pluginId: id)
        self.nativeBroker.releaseAll(pluginId: id)
        self.localMediaStore.removeAll(pluginId: id)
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
        var old = removed.compactMap { self.accounts.removeValue(forKey: $0) }
        var connectionsToStart: [MellowsgramPluginAccount] = []
        for account in active {
            if let connection = self.accounts[account.id], connection.sourceIdentity === account.sourceIdentity {
                connection.sendText = account.sendText
                continue
            }
            if let previous = self.accounts.removeValue(forKey: account.id) {
                old.append(previous)
            }
            connectionsToStart.append(account)
        }
        self.lock.unlock()
        // Starting or disposing a signal can synchronously call back into the
        // manager. Never do either while holding the non-recursive lock.
        for connection in old { connection.disposable.dispose() }
        for account in connectionsToStart {
            let disposable = account.messageEvents.start(next: { [weak self] event in
                self?.deliverMessage(accountId: account.id, event: event)
            })
            self.lock.lock()
            self.accounts[account.id] = AccountConnection(sourceIdentity: account.sourceIdentity, sendText: account.sendText, disposable: disposable)
            self.lock.unlock()
        }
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
        guard !self.safetyCoordinator.current.safeModeEnabled else { completion(data); return }
        self.lock.lock()
        let runtimes = Array(self.runtimes.values)
        self.lock.unlock()
        let active = runtimes.filter { $0.hasPermission(.mtprotoIntercept) }.sorted { $0.package.manifest.id < $1.package.manifest.id }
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
        guard self.enabledIds.contains(pluginId), !self.safetyCoordinator.current.safeModeEnabled else { self.lock.unlock(); return }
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
        let runtime = self.runtimes.removeValue(forKey: pluginId)
        self.enabledIds.remove(pluginId)
        self.menuItemsByPlugin.removeValue(forKey: pluginId)
        self.persistEnabledLocked()
        self.lock.unlock()
        runtime?.stop()
        self.cancelUI(pluginId: pluginId)
        self.nativeBroker.releaseAll(pluginId: pluginId)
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

    public func emitMessageAction(id: String, messageKey: String) {
        self.lock.lock()
        let runtimes = Array(self.runtimes.values)
        self.lock.unlock()
        let payload = ["id": id, "messageKey": messageKey]
        for runtime in runtimes where runtime.hasPermission(.messagesRead) && runtime.hasPermission(.menu) {
            runtime.emit("message.action", payload: payload)
        }
    }

    private func deliverMessage(accountId: Int64, event: MellowsgramPluginMessageSnapshot) {
        self.lock.lock()
        let runtimes = Array(self.runtimes.values)
        self.lock.unlock()
        let active = runtimes.filter { $0.hasPermission(.messagesRead) }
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

    private func persistFullAccessLocked() {
        if let data = try? JSONEncoder().encode(self.fullAccessIds.sorted()) {
            try? data.write(to: self.directory.appendingPathComponent("full-access.json"), options: .atomic)
        }
    }

    private func publishSnapshots() {
        self.snapshotsPromise.set(self.installed())
    }
}
