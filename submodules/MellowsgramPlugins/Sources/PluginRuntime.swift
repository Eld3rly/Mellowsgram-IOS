import Foundation
import JavaScriptCore

@objc private protocol MellowsgramPluginHostExports: JSExport {
    func on(_ event: String, _ callback: JSValue)
    func menuItem(_ id: String, _ title: String, _ iconName: String)
    func sendText(_ accountId: String, _ peerId: String, _ text: String)
    func storageGet(_ key: String) -> String?
    func storageSet(_ key: String, _ value: String)
    func settingGet(_ key: String) -> JSValue?
    func networkRequest(_ url: String, _ options: String, _ callback: JSValue)
    func log(_ text: String)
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
}

final class MellowsgramPluginRuntime {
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
        network: Object.freeze({request: (url, options, callback) => __mellowsgramHost.networkRequest(String(url), JSON.stringify(options || {}), callback)}),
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
    private let networkClient = MellowsgramPluginNetworkClient()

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
        self.networkClient.cancel()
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
        } else if event == "settings.changed" || event == "settings.button" {
            allowed = self.hasPermission(.settings)
        } else {
            allowed = false
        }
        guard allowed, callback.isObject, (self.callbacks[event]?.count ?? 0) < 32 else { return }
        self.callbacks[event, default: []].append(callback)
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
