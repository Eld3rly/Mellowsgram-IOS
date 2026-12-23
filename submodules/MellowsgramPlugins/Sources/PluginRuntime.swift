import Foundation
import JavaScriptCore
import Postbox

@objc private protocol MellowsgramPluginHostExports: JSExport {
    func on(_ event: String, _ callback: JSValue)
    func menuItem(_ id: String, _ title: String)
    func sendText(_ accountId: String, _ peerId: String, _ text: String)
    func storageGet(_ key: String) -> String?
    func storageSet(_ key: String, _ value: String)
    func settingGet(_ key: String) -> JSValue?
    func log(_ text: String)
}

private final class MellowsgramPluginHost: NSObject, MellowsgramPluginHostExports {
    weak var runtime: MellowsgramPluginRuntime?

    init(runtime: MellowsgramPluginRuntime) {
        self.runtime = runtime
    }

    func on(_ event: String, _ callback: JSValue) { self.runtime?.register(event: event, callback: callback) }
    func menuItem(_ id: String, _ title: String) { self.runtime?.registerMenu(id: id, title: title) }
    func sendText(_ accountId: String, _ peerId: String, _ text: String) { self.runtime?.sendText(accountId: accountId, peerId: peerId, text: text) }
    func storageGet(_ key: String) -> String? { self.runtime?.storageGet(key: key) }
    func storageSet(_ key: String, _ value: String) { self.runtime?.storageSet(key: key, value: value) }
    func settingGet(_ key: String) -> JSValue? { self.runtime?.settingGet(key: key) }
    func log(_ text: String) { self.runtime?.log(text) }
}

final class MellowsgramPluginRuntime {
    private static let bootstrap = """
    (function () {
      'use strict';
      const api = {
        on: (event, handler) => __mellowsgramHost.on(String(event), handler),
        menu: Object.freeze({add: (id, title) => __mellowsgramHost.menuItem(String(id), String(title))}),
        sendText: (accountId, peerId, text) => __mellowsgramHost.sendText(String(accountId), String(peerId), String(text)),
        storage: Object.freeze({
          get: key => { const raw = __mellowsgramHost.storageGet(String(key)); return raw == null ? null : JSON.parse(raw); },
          set: (key, value) => __mellowsgramHost.storageSet(String(key), JSON.stringify(value))
        }),
        settings: Object.freeze({get: key => __mellowsgramHost.settingGet(String(key))}),
        log: text => __mellowsgramHost.log(String(text))
      };
      Object.defineProperty(globalThis, 'Mellowsgram', {value: Object.freeze(api), writable: false, configurable: false});
    })();
    """

    let package: MellowsgramPluginPackage
    private weak var manager: MellowsgramPluginManager?
    private let queue: DispatchQueue
    private let stateLock = NSLock()
    private var active = true
    private var context: JSContext?
    private var host: MellowsgramPluginHost?
    private var callbacks: [String: [JSValue]] = [:]

    init(package: MellowsgramPluginPackage, manager: MellowsgramPluginManager) {
        self.package = package
        self.manager = manager
        self.queue = DispatchQueue(label: "cc.mellowsgram.plugin.\(package.manifest.id)", qos: .utility)
        self.queue.async { [weak self] in self?.load() }
    }

    func hasPermission(_ permission: MellowsgramPluginPermission) -> Bool {
        return self.package.manifest.permissions.contains(permission)
    }

    func stop() {
        self.stateLock.lock()
        self.active = false
        self.stateLock.unlock()
        self.queue.async { [weak self] in
            self?.callbacks.removeAll()
            self?.context = nil
            self?.host = nil
        }
    }

    func emit(_ event: String, payload: [String: Any]) {
        self.queue.async { [weak self] in
            guard let self, self.isActive else { return }
            for callback in self.callbacks[event] ?? [] {
                callback.call(withArguments: [payload])
            }
        }
    }

    func transform(direction: MellowsgramPluginNetworkDirection, method: String, data: Data, completion: @escaping (Data?) -> Void) {
        self.queue.async { [weak self] in
            guard let self, self.isActive else { completion(nil); return }
            let event = "mtproto.\(direction.rawValue)"
            var current = data
            for callback in self.callbacks[event] ?? [] {
                let payload: [String: Any] = ["method": method, "base64": current.base64EncodedString()]
                let result = callback.call(withArguments: [payload])
                if let encoded = result?.forProperty("base64"), encoded.isString,
                   let replacement = Data(base64Encoded: encoded.toString()), replacement.count <= 64 * 1024 {
                    current = replacement
                }
            }
            completion(current)
        }
    }

    fileprivate func register(event: String, callback: JSValue) {
        let allowed: Bool
        if event.hasPrefix("message.") {
            allowed = self.hasPermission(.messagesRead) && ["message.added", "message.edited", "message.deleted"].contains(event)
        } else if event.hasPrefix("menu.") {
            allowed = self.hasPermission(.menu)
        } else if event == "mtproto.request" || event == "mtproto.response" {
            allowed = self.hasPermission(.mtprotoIntercept)
        } else if event == "settings.changed" {
            allowed = self.hasPermission(.settings)
        } else {
            allowed = false
        }
        guard allowed, callback.isObject, (self.callbacks[event]?.count ?? 0) < 32 else { return }
        self.callbacks[event, default: []].append(callback)
    }

    fileprivate func registerMenu(id: String, title: String) {
        guard self.hasPermission(.menu), id.range(of: #"\A[a-zA-Z0-9_-]{1,60}\z"#, options: .regularExpression) != nil,
              !title.isEmpty, title.count <= 60 else { return }
        self.manager?.registerMenuItem(pluginId: self.package.manifest.id, id: id, title: title)
    }

    fileprivate func sendText(accountId: String, peerId: String, text: String) {
        guard self.hasPermission(.messagesSend), let account = Int64(accountId), let peer = Int64(peerId) else { return }
        self.manager?.sendText(accountId: account, peerId: PeerId(peer), text: text)
    }

    fileprivate func storageGet(key: String) -> String? {
        guard self.hasPermission(.storage) else { return nil }
        return self.manager?.storageGet(pluginId: self.package.manifest.id, key: key)
    }

    fileprivate func storageSet(key: String, value: String) {
        guard self.hasPermission(.storage) else { return }
        self.manager?.storageSet(pluginId: self.package.manifest.id, key: key, value: value)
    }

    fileprivate func settingGet(key: String) -> JSValue? {
        guard self.hasPermission(.settings), let context = self.context,
              let value = self.manager?.settingValue(pluginId: self.package.manifest.id, key: key) else { return nil }
        return JSValue(bool: value, in: context)
    }

    fileprivate func log(_ text: String) {
        print("Mellowsgram plugin \(self.package.manifest.id): \(text.prefix(500))")
    }

    private var isActive: Bool {
        self.stateLock.lock()
        let result = self.active
        self.stateLock.unlock()
        return result
    }

    private func load() {
        guard self.isActive, let context = JSContext() else { return }
        self.context = context
        let host = MellowsgramPluginHost(runtime: self)
        self.host = host
        context.exceptionHandler = { [weak self] _, exception in
            guard let self, let exception else { return }
            self.manager?.reportRuntimeError(pluginId: self.package.manifest.id, message: exception.toString())
        }
        context.setObject(host, forKeyedSubscript: "__mellowsgramHost" as NSString)
        context.evaluateScript(Self.bootstrap)
        context.evaluateScript(self.package.source, withSourceURL: URL(string: "mellowsgram-plugin://\(self.package.manifest.id)")!)
    }
}
