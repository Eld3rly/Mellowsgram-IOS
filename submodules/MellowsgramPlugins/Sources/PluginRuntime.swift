import Foundation
@preconcurrency import JavaScriptCore

@objc private protocol MellowsgramPluginHostExports: JSExport {
    func on(_ event: String, _ callback: JSValue)
    func menuItem(_ id: String, _ title: String, _ iconName: String)
    func sendText(_ accountId: String, _ peerId: String, _ text: String)
    func storageGet(_ key: String) -> String?
    func storageSet(_ key: String, _ value: String)
    func settingGet(_ key: String) -> JSValue?
    func networkRequest(_ url: String, _ options: String, _ callback: JSValue)
    func log(_ text: String)
    func hookAdd(_ className: String, _ selector: String, _ phase: String, _ callback: JSValue) -> String?
    func hookRemove(_ token: String)
    func hookCatalog(_ query: String, _ offset: Int, _ limit: Int) -> String
    func nativeClasses() -> String
    func nativeDescribe(_ className: String, _ selector: String) -> String
    func nativeCall(_ handle: String, _ selector: String, _ arguments: String) -> String
    func nativeRelease(_ handle: String)
    func objectRequest(_ kind: String, _ options: String, _ callback: JSValue)
    func uiRequest(_ kind: String, _ payload: String, _ callback: JSValue)
    func historyRefresh()
    func mediaList() -> String
    func mediaRemove(_ token: String) -> Bool
    func mediaBegin(_ kind: String, _ name: String) -> String?
    func mediaAppend(_ token: String, _ base64: String) -> Bool
    func mediaFinish(_ token: String, _ callback: JSValue)
    func mediaCancel(_ token: String) -> Bool
}

private final class MellowsgramPluginHost: NSObject, MellowsgramPluginHostExports {
    weak var runtime: MellowsgramPluginRuntime?

    init(runtime: MellowsgramPluginRuntime) {
        self.runtime = runtime
    }

    func on(_ event: String, _ callback: JSValue) { self.runtime?.register(event: event, callback: callback) }
    func menuItem(_ id: String, _ title: String, _ iconName: String) { self.runtime?.registerMenu(id: id, title: title, iconName: iconName) }
    func sendText(_ accountId: String, _ peerId: String, _ text: String) { self.runtime?.sendText(accountId: accountId, peerId: peerId, text: text) }
    func storageGet(_ key: String) -> String? { self.runtime?.storageGet(key: key) }
    func storageSet(_ key: String, _ value: String) { self.runtime?.storageSet(key: key, value: value) }
    func settingGet(_ key: String) -> JSValue? { self.runtime?.settingGet(key: key) }
    func networkRequest(_ url: String, _ options: String, _ callback: JSValue) { self.runtime?.networkRequest(url: url, options: options, callback: callback) }
    func log(_ text: String) { self.runtime?.log(text) }
    func hookAdd(_ className: String, _ selector: String, _ phase: String, _ callback: JSValue) -> String? { return self.runtime?.hookAdd(className: className, selector: selector, phase: phase, callback: callback) }
    func hookRemove(_ token: String) { self.runtime?.hookRemove(token: token) }
    func hookCatalog(_ query: String, _ offset: Int, _ limit: Int) -> String { self.runtime?.hookCatalog(query: query, offset: offset, limit: limit) ?? "[]" }
    func nativeClasses() -> String { return self.runtime?.nativeClasses() ?? "[]" }
    func nativeDescribe(_ className: String, _ selector: String) -> String { return self.runtime?.nativeDescribe(className: className, selector: selector) ?? "[]" }
    func nativeCall(_ handle: String, _ selector: String, _ arguments: String) -> String { return self.runtime?.nativeCall(handle: handle, selector: selector, arguments: arguments) ?? "{\"error\":\"Runtime unavailable\"}" }
    func nativeRelease(_ handle: String) { self.runtime?.nativeRelease(handle: handle) }
    func objectRequest(_ kind: String, _ options: String, _ callback: JSValue) { self.runtime?.objectRequest(kind: kind, options: options, callback: callback) }
    func uiRequest(_ kind: String, _ payload: String, _ callback: JSValue) { self.runtime?.uiRequest(kind: kind, payload: payload, callback: callback) }
    func historyRefresh() { self.runtime?.historyRefresh() }
    func mediaList() -> String { self.runtime?.mediaList() ?? "[]" }
    func mediaRemove(_ token: String) -> Bool { self.runtime?.mediaRemove(token: token) ?? false }
    func mediaBegin(_ kind: String, _ name: String) -> String? { self.runtime?.mediaBegin(kind: kind, name: name) }
    func mediaAppend(_ token: String, _ base64: String) -> Bool { self.runtime?.mediaAppend(token: token, base64: base64) ?? false }
    func mediaFinish(_ token: String, _ callback: JSValue) { self.runtime?.mediaFinish(token: token, callback: callback) }
    func mediaCancel(_ token: String) -> Bool { self.runtime?.mediaCancel(token: token) ?? false }
}

// JavaScriptCore state is confined to the runtime's serial queue. The active
// flag is protected by stateLock when accessed from other queues.
final class MellowsgramPluginRuntime: @unchecked Sendable {
    // Accessed only on the JavaScript queue.
    private var uiHookDepth = 0
    private static let bootstrap = """
    (function () {
      'use strict';
      const api = {
        on: (event, handler) => __mellowsgramHost.on(String(event), handler),
        menu: Object.freeze({add: (id, title, options = {}) => __mellowsgramHost.menuItem(String(id), String(title), String(options && options.icon || 'puzzlepiece.extension'))}),
        sendText: (accountId, peerId, text) => __mellowsgramHost.sendText(String(accountId), String(peerId), String(text)),
        storage: Object.freeze({
          get: key => { const raw = __mellowsgramHost.storageGet(String(key)); return raw == null ? null : JSON.parse(raw); },
          set: (key, value) => __mellowsgramHost.storageSet(String(key), JSON.stringify(value))
        }),
        settings: Object.freeze({get: key => __mellowsgramHost.settingGet(String(key))}),
        history: Object.freeze({refresh: () => __mellowsgramHost.historyRefresh()}),
        media: Object.freeze({
          pick: (kind, options = {}) => new Promise(resolve => __mellowsgramHost.uiRequest(
            'media.pick', JSON.stringify({title: options.title || 'Choose a media file', placeholder: String(kind)}),
            result => resolve(result && result.media ? result.media : null))),
          list: () => JSON.parse(__mellowsgramHost.mediaList()),
          remove: token => __mellowsgramHost.mediaRemove(String(token)),
          begin: (kind, name) => __mellowsgramHost.mediaBegin(String(kind), String(name)),
          append: (token, base64) => __mellowsgramHost.mediaAppend(String(token), String(base64)),
          finish: token => new Promise(resolve => __mellowsgramHost.mediaFinish(String(token), resolve)),
          cancel: token => __mellowsgramHost.mediaCancel(String(token)),
          create: async ({kind, name, base64}) => {
            const token = __mellowsgramHost.mediaBegin(String(kind), String(name));
            if (!token) throw new Error('Cannot create local media');
            try {
              const data = String(base64);
              for (let i = 0; i < data.length; i += 65536) {
                if (!__mellowsgramHost.mediaAppend(token, data.slice(i, i + 65536))) throw new Error('Invalid media data');
              }
              return await new Promise(resolve => __mellowsgramHost.mediaFinish(token, resolve));
            } finally { __mellowsgramHost.mediaCancel(token); }
          }
        }),
        network: Object.freeze({request: (url, options, callback) => __mellowsgramHost.networkRequest(String(url), JSON.stringify(options || {}), callback)}),
        hooks: Object.freeze({catalog: (options = {}) => JSON.parse(__mellowsgramHost.hookCatalog(String(options.query || ''), Number(options.offset || 0), Number(options.limit || 100))), add: spec => {
          spec = spec || {};
          let token;
          if (spec.name) {
            if (typeof spec.handler !== 'function') throw new Error('Hook handler must be a function');
            const name = String(spec.name);
            const selector = name.replace('.', '_');
            token = __mellowsgramHost.hookAdd('Mellowsgram.UI', selector, 'after', context => {
              const value = spec.handler({name, value: context.result, context: context.args[1] || null});
              return value === undefined ? undefined : {result: value};
            });
          } else {
            token = __mellowsgramHost.hookAdd(String(spec.className || ''), String(spec.selector || ''), String(spec.phase || 'before'), spec.handler);
          }
          if (!token) throw new Error('Hook registration rejected');
          return Object.freeze({remove: () => __mellowsgramHost.hookRemove(String(token))});
        }}),
        native: Object.freeze({
          classes: () => JSON.parse(__mellowsgramHost.nativeClasses()),
          describe: (className, selector) => JSON.parse(__mellowsgramHost.nativeDescribe(String(className), String(selector || ''))),
          release: handle => __mellowsgramHost.nativeRelease(String(handle)),
          call: (handle, selector, args) => {
            const response = JSON.parse(__mellowsgramHost.nativeCall(String(handle), String(selector), JSON.stringify(args || [])));
            if (response && response.error) throw new Error(String(response.error));
            return response ? response.value : null;
          }
        }),
        objects: Object.freeze({
          get: (kind, options = {}) => new Promise((resolve, reject) => {
            __mellowsgramHost.objectRequest(String(kind), JSON.stringify(options), result => {
              if (result && result.error) reject(new Error(String(result.error)));
              else resolve(result);
            });
          })
        }),
        ui: Object.freeze({
          alert: options => new Promise(resolve => __mellowsgramHost.uiRequest('alert', JSON.stringify(options || {}), resolve)),
          confirm: options => new Promise(resolve => __mellowsgramHost.uiRequest('confirm', JSON.stringify(options || {}), result => resolve(result && result.confirmed === true))),
          prompt: options => new Promise(resolve => __mellowsgramHost.uiRequest('prompt', JSON.stringify(options || {}), result => resolve(result && Object.prototype.hasOwnProperty.call(result, 'value') ? result.value : result))),
          form: options => new Promise(resolve => __mellowsgramHost.uiRequest('form', JSON.stringify(options || {}), result => resolve(result && Object.prototype.hasOwnProperty.call(result, 'values') ? result.values : result)))
        }),
        log: text => __mellowsgramHost.log(String(text))
      };
      Object.defineProperty(globalThis, 'Mellowsgram', {value: Object.freeze(api), writable: false, configurable: false});
    })();
    """

    let package: MellowsgramPluginPackage
    private weak var manager: MellowsgramPluginManager?
    private let queue: DispatchQueue
    private let queueKey = DispatchSpecificKey<Void>()
    private let stateLock = NSLock()
    private var active = true
    private var context: JSContext?
    private var host: MellowsgramPluginHost?
    private var callbacks: [String: [JSValue]] = [:]
    private var hookTokens: Set<String> = []
    private let networkClient = MellowsgramPluginNetworkClient()

    init(package: MellowsgramPluginPackage, manager: MellowsgramPluginManager) {
        self.package = package
        self.manager = manager
        self.queue = DispatchQueue(label: "cc.mellowsgram.plugin.\(package.manifest.id)", qos: .utility)
        self.queue.setSpecific(key: self.queueKey, value: ())
        self.queue.async { [weak self] in self?.load() }
    }

    func hasPermission(_ permission: MellowsgramPluginPermission) -> Bool {
        return self.manager?.permissionAllowed(pluginId: self.package.manifest.id, permission: permission) ?? false
    }

    func stop() {
        self.stateLock.lock()
        self.active = false
        self.stateLock.unlock()
        self.networkClient.cancel()
        self.manager?.cancelStagedLocalMedia(pluginId: self.package.manifest.id)
        self.manager?.removeHooks(pluginId: self.package.manifest.id)
        self.queue.async { [weak self] in
            self?.callbacks.removeAll()
            self?.hookTokens.removeAll()
            self?.context = nil
            self?.host = nil
        }
    }

    func emit(_ event: String, payload: [String: Any]) {
        self.queue.async { [weak self] in
            guard let self, self.isActive else { return }
            for callback in self.callbacks[event] ?? [] {
                let executionId = self.manager?.beginExecution(pluginId: self.package.manifest.id, phase: "javascript.callback")
                callback.call(withArguments: [payload])
                self.manager?.endExecution(executionId)
                self.reportContextExceptionIfNeeded()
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
                let executionId = self.manager?.beginExecution(pluginId: self.package.manifest.id, hookClass: "MTProto", hookSelector: method, phase: event)
                let result = callback.call(withArguments: [payload])
                self.manager?.endExecution(executionId)
                self.reportContextExceptionIfNeeded()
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
            allowed = self.hasPermission(.messagesRead) && (["message.added", "message.edited", "message.deleted"].contains(event)
                || (event == "message.action" && self.hasPermission(.menu)))
        } else if event.hasPrefix("menu.") {
            allowed = self.hasPermission(.menu)
        } else if event == "mtproto.request" || event == "mtproto.response" {
            allowed = self.hasPermission(.mtprotoIntercept)
        } else if event == "settings.changed" || event == "settings.button" {
            allowed = self.hasPermission(.settings)
        } else {
            allowed = false
        }
        guard allowed, callback.isObject, (self.callbacks[event]?.count ?? 0) < 32 else { return }
        self.callbacks[event, default: []].append(callback)
    }

    fileprivate func hookAdd(className: String, selector: String, phase rawPhase: String, callback: JSValue) -> String? {
        guard self.hasPermission(.hooksMethods), callback.isObject,
              className.range(of: #"\A[A-Za-z_][A-Za-z0-9_.]{0,127}\z"#, options: .regularExpression) != nil,
              selector.range(of: #"\A[A-Za-z_][A-Za-z0-9_:]{0,127}\z"#, options: .regularExpression) != nil,
              let phase = MellowsgramPluginHookPhase(rawValue: rawPhase) else { return nil }
        if className == MellowsgramPluginUIHook.className {
            guard phase == .after, let hook = MellowsgramPluginUIHook.from(selector: selector),
                  self.hasPermission(.messagesRead),
                  hook != .messageActions || self.hasPermission(.menu) else { return nil }
        }
        if className.hasPrefix("TelegramUI.") {
            guard self.hasPermission(.nativeFullAccess),
                  let descriptor = self.manager?.swiftHookDescriptor(className: className, selector: selector),
                  !descriptor.requiresMessageRead || self.hasPermission(.messagesRead),
                  phase != .replace || descriptor.canReplaceResult else { return nil }
        }
        let token = self.manager?.registerHook(pluginId: self.package.manifest.id, className: className, selector: selector, phase: phase) { [weak self] context in
            guard let self, self.isActive else { return .unchanged }
            let decision = self.invokeHookCallback(callback, context: context, phase: phase)
            guard className == MellowsgramPluginUIHook.className else { return decision }
            return self.tagUIHookDecision(decision, selector: selector, previous: context.result)
        }
        if let token { self.hookTokens.insert(token) }
        return token
    }

    // Stamp new local entries and media references with the calling plugin's
    // identity. Values supplied by JavaScript cannot select another plugin's files.
    private func tagUIHookDecision(_ decision: MellowsgramPluginHookDecision, selector: String, previous: MellowsgramPluginNativeValue?) -> MellowsgramPluginHookDecision {
        guard case let .result(value) = decision else { return decision }
        let pluginId = self.package.manifest.id
        if selector == MellowsgramPluginUIHook.historyProject.selector, case let .array(items) = value {
            var known = Set<String>()
            if case let .array(originals)? = previous {
                for original in originals {
                    if case let .dictionary(fields) = original,
                       case let .string(owner)? = fields["$pluginId"], case let .string(id)? = fields["localId"] {
                        known.insert(owner + ":" + id)
                    }
                }
            }
            return .result(.array(items.map { item in
                guard case var .dictionary(fields) = item, fields["localId"] != nil else { return item }
                if case let .string(owner)? = fields["$pluginId"], case let .string(id)? = fields["localId"],
                   known.contains(owner + ":" + id) {
                    return item
                }
                fields["$pluginId"] = .string(pluginId)
                return .dictionary(fields)
            }))
        }
        if selector == MellowsgramPluginUIHook.mediaResolve.selector, case var .dictionary(fields) = value,
           case let .string(token)? = fields["localMedia"] {
            if case let .dictionary(old)? = previous, old["localMedia"] == .string(token),
               let owner = old["$mediaOwner"] {
                fields["$mediaOwner"] = owner
            } else {
                fields["$mediaOwner"] = .string(pluginId)
            }
            return .result(.dictionary(fields))
        }
        return decision
    }

    fileprivate func historyRefresh() {
        guard self.uiHookDepth == 0, self.hasPermission(.hooksMethods), self.hasPermission(.messagesRead) else { return }
        self.manager?.requestHistoryProjectionRefresh()
    }

    fileprivate func mediaList() -> String {
        guard self.hasPermission(.localMedia),
              let items = self.manager?.listLocalMedia(pluginId: self.package.manifest.id),
              let data = try? JSONSerialization.data(withJSONObject: items),
              let json = String(data: data, encoding: .utf8) else { return "[]" }
        return json
    }

    fileprivate func mediaRemove(token: String) -> Bool {
        guard self.hasPermission(.localMedia) else { return false }
        return self.manager?.removeLocalMedia(token: token, pluginId: self.package.manifest.id) ?? false
    }

    fileprivate func mediaBegin(kind: String, name: String) -> String? {
        guard self.isActive, self.hasPermission(.localMedia) else { return nil }
        return self.manager?.beginLocalMedia(kind: kind, name: name, pluginId: self.package.manifest.id)
    }

    fileprivate func mediaAppend(token: String, base64: String) -> Bool {
        guard self.isActive, self.hasPermission(.localMedia) else { return false }
        return self.manager?.appendLocalMedia(token: token, base64: base64, pluginId: self.package.manifest.id) ?? false
    }

    fileprivate func mediaCancel(token: String) -> Bool {
        return self.manager?.cancelLocalMedia(token: token, pluginId: self.package.manifest.id) ?? false
    }

    fileprivate func mediaFinish(token: String, callback: JSValue) {
        guard self.isActive, self.hasPermission(.localMedia), callback.isObject else { return }
        Task {
            let result = try? await self.manager?.finishLocalMedia(token: token, pluginId: self.package.manifest.id)
            self.queue.async {
                guard self.isActive else { return }
                let response: Any = result.map { $0 as Any } ?? NSNull()
                callback.call(withArguments: [response])
                self.reportContextExceptionIfNeeded()
            }
        }
    }

    fileprivate func hookRemove(token: String) {
        guard self.hookTokens.remove(token) != nil else { return }
        self.manager?.removeHook(token: token)
    }

    fileprivate func hookCatalog(query: String, offset: Int, limit: Int) -> String {
        guard self.hasPermission(.hooksMethods), let manager = self.manager else { return "[]" }
        return (try? self.jsonString(manager.hookCatalog(query: String(query.prefix(128)), offset: offset, limit: limit))) ?? "[]"
    }

    fileprivate func nativeClasses() -> String {
        guard self.hasPermission(.nativeReflection) else { return "[]" }
        let value = self.manager?.nativeBroker.classes() ?? []
        return (try? self.jsonString(value)) ?? "[]"
    }

    fileprivate func nativeDescribe(className: String, selector: String) -> String {
        guard self.hasPermission(.nativeReflection) else { return "[]" }
        let value = self.manager?.nativeBroker.describe(className, selector: selector.isEmpty ? nil : selector) ?? []
        return (try? self.jsonString(value)) ?? "[]"
    }

    fileprivate func nativeCall(handle: String, selector: String, arguments: String) -> String {
        guard self.hasPermission(.nativeReflection) else { return "{\"error\":\"Native reflection permission denied\"}" }
        guard let data = arguments.data(using: .utf8), let raw = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return "{\"error\":\"Arguments must be an array of safe values\"}"
        }
        do {
            let values = try raw.map { try MellowsgramPluginValueCodec.decode($0) }
            let executionId = self.manager?.beginExecution(pluginId: self.package.manifest.id, hookClass: "native", hookSelector: selector, phase: "native.reflection.call")
            defer { self.manager?.endExecution(executionId) }
            let result = try self.manager?.nativeBroker.call(handle: handle, pluginId: self.package.manifest.id, selector: selector, arguments: values) ?? .null
            return try self.jsonString(["value": MellowsgramPluginValueCodec.object(result)])
        } catch {
            return (try? self.jsonString(["error": error.localizedDescription])) ?? "{\"error\":\"Native call failed\"}"
        }
    }

    fileprivate func nativeRelease(handle: String) {
        self.manager?.nativeBroker.release(handle: handle, pluginId: self.package.manifest.id)
    }

    fileprivate func objectRequest(kind: String, options: String, callback: JSValue) {
        guard callback.isObject, self.hasPermission(.nativeFullAccess),
              ["chat", "message", "profile"].contains(kind),
              let data = options.data(using: .utf8), data.count <= 1024,
              let values = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            callback.call(withArguments: [["error": "Native object request rejected"]])
            return
        }
        self.manager?.requestObject(pluginId: self.package.manifest.id, kind: kind, options: values) { [weak self] result in
            guard let self else { return }
            self.queue.async {
                guard self.isActive else {
                    if let handle = result["handle"] as? String { self.nativeRelease(handle: handle) }
                    return
                }
                callback.call(withArguments: [result])
                self.reportContextExceptionIfNeeded()
            }
        }
    }

    fileprivate func uiRequest(kind: String, payload: String, callback: JSValue) {
        let permission: MellowsgramPluginPermission = kind == "media.pick" ? .localMedia : (kind == "form" ? .uiCustom : .uiDialogs)
        guard self.hasPermission(permission), callback.isObject,
              let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = object["title"] as? String, !title.isEmpty, title.count <= 120 else {
            callback.call(withArguments: [["error": "UI permission or payload rejected"]])
            return
        }
        if kind == "media.pick" && !["photo", "video", "voice", "videoNote", "document"].contains(object["placeholder"] as? String ?? "") {
            callback.call(withArguments: [["error": "Unsupported media kind"]])
            return
        }
        let request = MellowsgramPluginUIRequest(
            id: UUID().uuidString,
            pluginId: self.package.manifest.id,
            kind: kind,
            title: String(title.prefix(120)),
            message: (object["message"] as? String).map { String($0.prefix(2_000)) },
            placeholder: (object["placeholder"] as? String).map { String($0.prefix(256)) },
            fields: Self.decodeUIFields(object["fields"])
        )
        let executionId = self.manager?.beginExecution(pluginId: self.package.manifest.id, phase: "native.ui." + kind)
        self.manager?.presentUI(request) { [weak self] result in
            guard let self else { return }
            if kind == "media.pick", let fields = result as? [String: Any], let url = fields["fileURL"] as? URL,
               let mediaKind = request.placeholder {
                let scoped = url.startAccessingSecurityScopedResource()
                Task {
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let imported = try? await self.manager?.importLocalMedia(url, kind: mediaKind, pluginId: self.package.manifest.id)
                    self.queue.async {
                        guard self.isActive else { return }
                        let response: Any = imported.map { $0 as Any } ?? NSNull()
                        callback.call(withArguments: [["media": response]])
                        self.manager?.endExecution(executionId)
                        self.reportContextExceptionIfNeeded()
                    }
                }
                return
            }
            self.queue.async {
                guard self.isActive else { return }
                callback.call(withArguments: [result])
                self.manager?.endExecution(executionId)
                self.reportContextExceptionIfNeeded()
            }
        }
    }

    fileprivate func registerMenu(id: String, title: String, iconName: String) {
        guard self.hasPermission(.menu), id.range(of: #"\A[a-zA-Z0-9_-]{1,60}\z"#, options: .regularExpression) != nil,
              !title.isEmpty, title.count <= 60 else { return }
        let safeIcon = iconName.range(of: #"\A[a-z0-9.]{1,64}\z"#, options: .regularExpression) == nil ? "puzzlepiece.extension" : iconName
        self.manager?.registerMenuItem(pluginId: self.package.manifest.id, id: id, title: title, iconName: safeIcon)
    }

    fileprivate func sendText(accountId: String, peerId: String, text: String) {
        guard self.hasPermission(.messagesSend), let account = Int64(accountId), let peer = Int64(peerId) else { return }
        self.manager?.sendText(accountId: account, peerId: peer, text: text)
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
        switch value {
        case let .boolean(boolean): return JSValue(bool: boolean, in: context)
        case let .number(number): return JSValue(double: number, in: context)
        }
    }

    fileprivate func networkRequest(url rawURL: String, options rawOptions: String, callback: JSValue) {
        guard callback.isObject else { return }
        guard self.hasPermission(.network), self.isActive,
              let url = URL(string: rawURL), url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), self.package.manifest.networkDomains?.contains(host) == true,
              url.user == nil, url.password == nil, (url.port == nil || url.port == 443),
              rawOptions.utf8.count <= 72 * 1024,
              let options = (try? JSONSerialization.jsonObject(with: Data(rawOptions.utf8))) as? [String: Any] else {
            callback.call(withArguments: [["error": "Network permission, domain, URL, or options rejected"]])
            return
        }
        guard (options["method"] == nil || options["method"] is String),
              (options["body"] == nil || options["body"] is String) else {
            callback.call(withArguments: [["error": "Invalid request method or body"]])
            return
        }
        let method = (options["method"] as? String ?? "GET").uppercased()
        guard method == "GET" || method == "POST" else {
            callback.call(withArguments: [["error": "Only GET and POST are supported"]])
            return
        }
        let body = options["body"] as? String ?? ""
        guard body.utf8.count <= 64 * 1024, method == "POST" || body.isEmpty else {
            callback.call(withArguments: [["error": "Request body is too large or invalid"]])
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 10.0
        if method == "POST" { request.httpBody = Data(body.utf8) }
        if let rawHeaders = options["headers"] {
            guard let headers = rawHeaders as? [String: String], headers.count <= 2, headers.allSatisfy({ key, value in
                ["accept", "content-type"].contains(key.lowercased()) && value.utf8.count <= 256
                    && value.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7f })
            }) else {
                callback.call(withArguments: [["error": "Only Accept and Content-Type headers are supported"]])
                return
            }
            for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        }
        self.networkClient.request(request) { [weak self] result in
            guard let self else { return }
            self.queue.async { [weak self] in
                guard let self, self.isActive else { return }
                callback.call(withArguments: [result])
            }
        }
    }

    fileprivate func log(_ text: String) {
        print("Mellowsgram plugin \(self.package.manifest.id): \(text.prefix(500))")
    }

    private func invokeHookCallback(_ callback: JSValue, context: MellowsgramPluginHookContext, phase: MellowsgramPluginHookPhase) -> MellowsgramPluginHookDecision {
        let payload: [String: Any] = [
            "className": context.className,
            "selector": context.selector,
            "args": context.arguments.map(MellowsgramPluginValueCodec.object),
            "result": context.result.map(MellowsgramPluginValueCodec.object) ?? NSNull()
        ]
        let invoke: () -> MellowsgramPluginHookDecision = {
            guard self.isActive else { return .unchanged }
            if context.className == MellowsgramPluginUIHook.className { self.uiHookDepth += 1 }
            defer {
                if context.className == MellowsgramPluginUIHook.className { self.uiHookDepth -= 1 }
            }
            let executionId = self.manager?.beginExecution(pluginId: self.package.manifest.id, hookClass: context.className, hookSelector: context.selector, phase: "hook.\(phase.rawValue)")
            let value = callback.call(withArguments: [payload])
            let decision = self.decodeHookDecision(value, phase: phase)
            self.manager?.endExecution(executionId)
            self.reportContextExceptionIfNeeded()
            return decision
        }
        if DispatchQueue.getSpecific(key: self.queueKey) != nil {
            return invoke()
        }
        let semaphore = DispatchSemaphore(value: 0)
        let resultLock = NSLock()
        var pendingResult: MellowsgramPluginHookDecision = .unchanged
        self.queue.async {
            let value = invoke()
            resultLock.lock()
            pendingResult = value
            resultLock.unlock()
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + .milliseconds(35)) == .timedOut {
            self.manager?.reportRuntimeError(pluginId: self.package.manifest.id, message: "Hook callback timed out")
            return .unchanged
        }
        resultLock.lock()
        defer { resultLock.unlock() }
        return pendingResult
    }

    private func decodeHookDecision(_ result: JSValue?, phase: MellowsgramPluginHookPhase) -> MellowsgramPluginHookDecision {
        guard let result, !result.isNull, !result.isUndefined else { return .unchanged }
        if let args = result.forProperty("args"), !args.isUndefined, let object = args.toObject() {
            if let values = try? MellowsgramPluginValueCodec.decode(object), case let .array(array) = values {
                return .arguments(array)
            }
        }
        if let replacement = result.forProperty("result"), !replacement.isUndefined,
           let value = try? MellowsgramPluginValueCodec.decode(replacement) {
            return .result(value)
        }
        if phase == .replace, let value = try? MellowsgramPluginValueCodec.decode(result) {
            return .result(value)
        }
        return .unchanged
    }

    private func reportContextExceptionIfNeeded() {
        guard let exception = self.context?.exception else { return }
        self.context?.exception = nil
        self.manager?.reportRuntimeError(pluginId: self.package.manifest.id, message: exception.toString())
    }

    private func jsonString(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [])
        return String(decoding: data, as: UTF8.self)
    }

    private static func decodeUIFields(_ raw: Any?) -> [MellowsgramPluginUIField]? {
        guard let values = raw as? [[String: Any]], values.count <= 32 else { return nil }
        return values.compactMap { value in
            guard let type = value["type"] as? String, ["text", "switch", "slider", "button"].contains(type),
                  let id = value["id"] as? String, id.count <= 60,
                  let title = value["title"] as? String, !title.isEmpty, title.count <= 120 else { return nil }
            return MellowsgramPluginUIField(type: type, id: id, title: title, placeholder: value["placeholder"] as? String, min: value["min"] as? Double, max: value["max"] as? Double, step: value["step"] as? Double)
        }
    }

    private var isActive: Bool {
        self.stateLock.lock()
        let result = self.active
        self.stateLock.unlock()
        return result
    }

    private func load() {
        guard self.isActive, let context = JSContext() else { return }
        let executionId = self.manager?.beginExecution(pluginId: self.package.manifest.id, phase: "plugin.load")
        defer { self.manager?.endExecution(executionId) }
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
        self.reportContextExceptionIfNeeded()
    }
}

private final class MellowsgramPluginNetworkClient: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct Pending {
        var data = Data()
        var response: HTTPURLResponse?
        var error: String?
        let completion: ([String: Any]) -> Void
    }

    private static let maxResponseBytes = 256 * 1024
    private let lock = NSLock()
    private var pending: [Int: Pending] = [:]
    private var windowStart = Date()
    private var requestsInWindow = 0
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10.0
        configuration.timeoutIntervalForResource = 10.0
        configuration.httpMaximumConnectionsPerHost = 2
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }()

    func request(_ request: URLRequest, completion: @escaping ([String: Any]) -> Void) {
        self.lock.lock()
        if Date().timeIntervalSince(self.windowStart) >= 60 {
            self.windowStart = Date()
            self.requestsInWindow = 0
        }
        guard self.requestsInWindow < 60 else {
            self.lock.unlock()
            completion(["error": "Network rate limit reached"])
            return
        }
        guard self.pending.count < 4 else {
            self.lock.unlock()
            completion(["error": "Too many concurrent requests"])
            return
        }
        self.requestsInWindow += 1
        let task = self.session.dataTask(with: request)
        self.pending[task.taskIdentifier] = Pending(completion: completion)
        self.lock.unlock()
        task.resume()
    }

    func cancel() {
        self.session.invalidateAndCancel()
        self.lock.lock()
        self.pending.removeAll()
        self.lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        self.lock.lock()
        if var state = self.pending[dataTask.taskIdentifier] {
            state.response = response as? HTTPURLResponse
            if response.expectedContentLength > Int64(Self.maxResponseBytes) || state.response == nil {
                state.error = "Response is too large or invalid"
            }
            self.pending[dataTask.taskIdentifier] = state
            let rejected = state.error != nil
            self.lock.unlock()
            completionHandler(rejected ? .cancel : .allow)
        } else {
            self.lock.unlock()
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        self.lock.lock()
        if var state = self.pending[dataTask.taskIdentifier] {
            if state.data.count + data.count > Self.maxResponseBytes {
                state.error = "Response exceeds 256 KB"
            } else {
                state.data.append(data)
            }
            self.pending[dataTask.taskIdentifier] = state
            let rejected = state.error != nil
            self.lock.unlock()
            if rejected { dataTask.cancel() }
        } else {
            self.lock.unlock()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        self.lock.lock()
        let state = self.pending.removeValue(forKey: task.taskIdentifier)
        self.lock.unlock()
        guard let state else { return }
        if let failure = state.error ?? error?.localizedDescription {
            state.completion(["error": String(failure.prefix(300))])
        } else {
            state.completion([
                "status": state.response?.statusCode ?? 0,
                "body": String(data: state.data, encoding: .utf8) ?? "",
                "base64": state.data.base64EncodedString()
            ])
        }
    }
}
