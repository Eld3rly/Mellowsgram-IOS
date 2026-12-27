import Foundation

public enum MellowsgramPluginPermission: String, Codable, CaseIterable, Equatable {
    case messagesRead = "messages.read"
    case messagesSend = "messages.send"
    case menu = "ui.menu"
    case settings = "ui.settings"
    case storage = "storage"
    case mtprotoIntercept = "mtproto.intercept"
    case network = "network"
    case hooksMethods = "hooks.methods"
    case nativeReflection = "native.reflection"
    case nativeFullAccess = "native.fullAccess"
    case uiDialogs = "ui.dialogs"
    case uiCustom = "ui.custom"
    case localMedia = "media.local"

    public var isDangerous: Bool {
        switch self {
        case .messagesRead, .messagesSend, .mtprotoIntercept, .network, .hooksMethods, .nativeReflection, .nativeFullAccess, .uiDialogs, .uiCustom, .localMedia: return true
        case .menu, .settings, .storage: return false
        }
    }

    public var warning: String {
        switch self {
        case .messagesRead: return "Read message text and chat IDs"
        case .messagesSend: return "Send messages from your accounts"
        case .menu: return "Add actions to message menus"
        case .settings: return "Add controls to plugin settings"
        case .storage: return "Save local plugin data"
        case .mtprotoIntercept: return "Read and change MTProto requests and responses"
        case .network: return "Send and receive HTTPS data from declared domains"
        case .hooksMethods: return "Register before, after, and replace hooks for approved methods"
        case .nativeReflection: return "Inspect and call methods exposed by the native broker"
        case .nativeFullAccess: return "Full Mellowsgram runtime access, including native handles and hook registry"
        case .uiDialogs: return "Show alerts, confirmations, and text prompts"
        case .uiCustom: return "Show declarative plugin forms and controls"
        case .localMedia: return "Import, create and display local media files"
        }
    }

    public var requiresSeparateConfirmation: Bool {
        return self == .nativeFullAccess
    }
}

public enum MellowsgramPluginSettingValue: Codable, Equatable {
    case boolean(Bool)
    case number(Double)

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let boolean = try? value.decode(Bool.self) {
            self = .boolean(boolean)
        } else {
            self = .number(try value.decode(Double.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case let .boolean(boolean): try value.encode(boolean)
        case let .number(number): try value.encode(number)
        }
    }
}

public enum MellowsgramPluginSettingType: String, Codable {
    case toggle = "switch"
    case slider
    case button
}

public struct MellowsgramPluginSetting: Codable, Equatable {
    public let id: String
    public let title: String
    public let type: MellowsgramPluginSettingType?
    public let defaultValue: MellowsgramPluginSettingValue?
    public let min: Double?
    public let max: Double?
    public let step: Double?

    public var kind: MellowsgramPluginSettingType { self.type ?? .toggle }
}

public struct MellowsgramPluginManifest: Codable, Equatable {
    public let id: String
    public let name: String
    public let version: String
    public let apiVersion: Int
    public let description: String?
    public let permissions: [MellowsgramPluginPermission]
    public let settings: [MellowsgramPluginSetting]?
    public let networkDomains: [String]?
}

public enum MellowsgramPluginPackageError: LocalizedError {
    case invalidExtension
    case tooLarge
    case invalidEncoding
    case missingManifest
    case invalidManifest
    case unsupportedVersion

    public var errorDescription: String? {
        switch self {
        case .invalidExtension: return "Choose a .plugin file."
        case .tooLarge: return "Plugin files may not exceed 512 KB."
        case .invalidEncoding: return "The plugin must be UTF-8 JavaScript."
        case .missingManifest: return "Missing mellowsgram-plugin manifest."
        case .invalidManifest: return "Invalid plugin metadata, permissions, settings, or network domains."
        case .unsupportedVersion: return "This plugin requires a newer plugin API."
        }
    }
}

public struct MellowsgramPluginPackage {
    public static let maxBytes = 512 * 1024
    public let manifest: MellowsgramPluginManifest
    public let source: String
    public let data: Data

    public init(url: URL) throws {
        guard url.pathExtension.lowercased() == "plugin" else {
            throw MellowsgramPluginPackageError.invalidExtension
        }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > Self.maxBytes {
            throw MellowsgramPluginPackageError.tooLarge
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        try self.init(data: data)
    }

    public init(data: Data) throws {
        guard data.count <= Self.maxBytes else { throw MellowsgramPluginPackageError.tooLarge }
        guard let source = String(data: data, encoding: .utf8) else { throw MellowsgramPluginPackageError.invalidEncoding }
        let pattern = #"\A\s*/\*\s*mellowsgram-plugin\s*\n([\s\S]*?)\*/"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
              let metadataRange = Range(match.range(at: 1), in: source) else {
            throw MellowsgramPluginPackageError.missingManifest
        }
        guard let manifest = try? JSONDecoder().decode(MellowsgramPluginManifest.self, from: Data(source[metadataRange].utf8)) else {
            throw MellowsgramPluginPackageError.invalidManifest
        }
        guard manifest.apiVersion >= 1 && manifest.apiVersion <= 3 else { throw MellowsgramPluginPackageError.unsupportedVersion }
        let validId = manifest.id.range(of: #"\A[a-zA-Z0-9][a-zA-Z0-9._-]{0,79}\z"#, options: .regularExpression) != nil
        guard validId, !manifest.id.contains(".."), !manifest.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              manifest.name.count <= 80, !manifest.version.isEmpty, manifest.version.count <= 40,
              Set(manifest.permissions.map(\.rawValue)).count == manifest.permissions.count else {
            throw MellowsgramPluginPackageError.invalidManifest
        }
        let settings = manifest.settings ?? []
        guard settings.count <= 20,
              Set(settings.map(\.id)).count == settings.count,
              settings.allSatisfy({ setting in
                  setting.id.range(of: #"\A[a-zA-Z0-9_-]{1,60}\z"#, options: .regularExpression) != nil
                      && !setting.title.isEmpty && setting.title.count <= 80
                      && Self.validSetting(setting)
              }), settings.isEmpty || manifest.permissions.contains(.settings) else {
            throw MellowsgramPluginPackageError.invalidManifest
        }
        let domains = manifest.networkDomains ?? []
        guard domains.count <= 10,
              Set(domains).count == domains.count,
              domains.allSatisfy(Self.validNetworkDomain),
              domains.isEmpty == !manifest.permissions.contains(.network) else {
            throw MellowsgramPluginPackageError.invalidManifest
        }
        self.manifest = manifest
        self.source = source
        self.data = data
    }

    private static func validSetting(_ setting: MellowsgramPluginSetting) -> Bool {
        switch setting.kind {
        case .toggle:
            guard case .boolean? = setting.defaultValue else { return false }
            return setting.min == nil && setting.max == nil && setting.step == nil
        case .slider:
            guard case let .number(value)? = setting.defaultValue,
                  let min = setting.min, let max = setting.max, let step = setting.step else { return false }
            return value.isFinite && min.isFinite && max.isFinite && step.isFinite
                && min >= -10_000 && max <= 10_000 && min < max
                && step >= 0.001 && step <= max - min && value >= min && value <= max
        case .button:
            return setting.defaultValue == nil && setting.min == nil && setting.max == nil && setting.step == nil
        }
    }

    private static func validNetworkDomain(_ domain: String) -> Bool {
        guard domain == domain.lowercased(), domain.count <= 253,
              domain != "localhost", !domain.hasSuffix(".local"),
              domain.range(of: #"\A[a-z0-9-]+(?:\.[a-z0-9-]+)+\z"#, options: .regularExpression) != nil,
              domain.split(separator: ".").allSatisfy({ !$0.hasPrefix("-") && !$0.hasSuffix("-") && $0.count <= 63 }),
              domain.split(separator: ".").last?.contains(where: { $0.isLetter }) == true else { return false }
        return true
    }
}
