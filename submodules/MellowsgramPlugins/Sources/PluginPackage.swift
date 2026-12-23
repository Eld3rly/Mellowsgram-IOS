import Foundation

public enum MellowsgramPluginPermission: String, Codable, CaseIterable, Equatable {
    case messagesRead = "messages.read"
    case messagesSend = "messages.send"
    case menu = "ui.menu"
    case settings = "ui.settings"
    case storage = "storage"
    case mtprotoIntercept = "mtproto.intercept"

    public var warning: String {
        switch self {
        case .messagesRead: return "Read message text and chat IDs"
        case .messagesSend: return "Send messages from your accounts"
        case .menu: return "Add actions to message menus"
        case .settings: return "Add switches to plugin settings"
        case .storage: return "Save local plugin data"
        case .mtprotoIntercept: return "Read and change MTProto requests and responses"
        }
    }
}

public struct MellowsgramPluginToggle: Codable, Equatable {
    public let id: String
    public let title: String
    public let defaultValue: Bool
}

public struct MellowsgramPluginManifest: Codable, Equatable {
    public let id: String
    public let name: String
    public let version: String
    public let apiVersion: Int
    public let description: String?
    public let permissions: [MellowsgramPluginPermission]
    public let settings: [MellowsgramPluginToggle]?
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
        case .invalidManifest: return "Invalid plugin name, ID, version, or permissions."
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
              let metadataRange = Range(match.range(at: 1), in: source),
              let manifest = try? JSONDecoder().decode(MellowsgramPluginManifest.self, from: Data(source[metadataRange].utf8)) else {
            throw MellowsgramPluginPackageError.missingManifest
        }
        guard manifest.apiVersion == 1 else { throw MellowsgramPluginPackageError.unsupportedVersion }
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
              }), settings.isEmpty || manifest.permissions.contains(.settings) else {
            throw MellowsgramPluginPackageError.invalidManifest
        }
        self.manifest = manifest
        self.source = source
        self.data = data
    }
}
