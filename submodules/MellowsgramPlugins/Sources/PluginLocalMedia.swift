import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

public struct MellowsgramPluginLocalMedia {
    public let token: String
    public let kind: String
    public let name: String
    public let mimeType: String
    public let size: Int64
    public let width: Int?
    public let height: Int?
    public let duration: Double?
    public let fileURL: URL
    public let previewURL: URL?
}

private struct MellowsgramLocalMediaRecord: Codable {
    let token: String
    let pluginId: String
    let kind: String
    let name: String
    let fileExtension: String
    let mimeType: String
    let size: Int64
    let width: Int?
    let height: Int?
    let duration: Double?
    let hasPreview: Bool
}

final class MellowsgramPluginLocalMediaStore {
    private let directory: URL
    private let lock = NSLock()
    private var records: [String: MellowsgramLocalMediaRecord] = [:]
    private struct StagedFile {
        let pluginId: String
        let kind: String
        let name: String
        let url: URL
        var size: Int64
    }
    private var staged: [String: StagedFile] = [:]
    private var importing: [UUID: (pluginId: String, size: Int64)] = [:]
    private static let kinds = Set(["photo", "video", "voice", "videoNote", "document"])
    private static let maxSize: Int64 = 1_073_741_824
    private static let pluginQuota: Int64 = 2_147_483_648
    private static let totalQuota: Int64 = 4_294_967_296

    // Called with the lock held. Include unfinished imports and staged files.
    private func hasCapacity(pluginId: String, additionalBytes: Int64, additionalCount: Int) -> Bool {
        let usage = self.records.values.map { ($0.pluginId, $0.size) }
            + self.staged.values.map { ($0.pluginId, $0.size) }
            + self.importing.values.map { ($0.pluginId, $0.size) }
        let owned = usage.filter { $0.0 == pluginId }
        return owned.count + additionalCount <= 256 && usage.count + additionalCount <= 1024
            && owned.reduce(Int64(0)) { $0 + $1.1 } + additionalBytes <= Self.pluginQuota
            && usage.reduce(Int64(0)) { $0 + $1.1 } + additionalBytes <= Self.totalQuota
    }

    private func reserve(pluginId: String, size: Int64) -> UUID? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.hasCapacity(pluginId: pluginId, additionalBytes: size, additionalCount: 1) else { return nil }
        let id = UUID()
        self.importing[id] = (pluginId, size)
        return id
    }

    private func releaseReservation(_ id: UUID) {
        self.lock.lock()
        self.importing.removeValue(forKey: id)
        self.lock.unlock()
    }

    init(directory: URL) {
        self.directory = directory.appendingPathComponent("LocalMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: self.directory.appendingPathComponent("Staging", isDirectory: true))
        let folders = (try? FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: nil)) ?? []
        for folder in folders {
            guard let uuid = UUID(uuidString: folder.lastPathComponent),
                  let data = try? Data(contentsOf: folder.appendingPathComponent("record.json")),
                  let record = try? JSONDecoder().decode(MellowsgramLocalMediaRecord.self, from: data),
                  record.token == uuid.uuidString.lowercased(), Self.validExtension(record.fileExtension) else { continue }
            self.records[record.token] = record
        }
    }

    private static func validExtension(_ value: String) -> Bool {
        return value.range(of: #"\A[a-z0-9]{1,16}\z"#, options: .regularExpression) != nil
    }

    private func folder(_ token: String) -> URL {
        return self.directory.appendingPathComponent(token, isDirectory: true)
    }

    private func snapshot(_ record: MellowsgramLocalMediaRecord) -> MellowsgramPluginLocalMedia {
        let folder = self.folder(record.token)
        return MellowsgramPluginLocalMedia(token: record.token, kind: record.kind, name: record.name,
            mimeType: record.mimeType, size: record.size, width: record.width, height: record.height,
            duration: record.duration, fileURL: folder.appendingPathComponent("asset." + record.fileExtension),
            previewURL: record.hasPreview ? folder.appendingPathComponent("preview.jpg") : nil)
    }

    func resolve(token: String, pluginId: String) -> MellowsgramPluginLocalMedia? {
        guard UUID(uuidString: token)?.uuidString.lowercased() == token else { return nil }
        self.lock.lock()
        let record = self.records[token]
        self.lock.unlock()
        guard let record, record.pluginId == pluginId else { return nil }
        let result = self.snapshot(record)
        return FileManager.default.fileExists(atPath: result.fileURL.path) ? result : nil
    }

    func list(pluginId: String) -> [[String: Any]] {
        self.lock.lock()
        let records = self.records.values.filter { $0.pluginId == pluginId }
        self.lock.unlock()
        return records.sorted { $0.token < $1.token }.map(Self.publicFields)
    }

    private static func publicFields(_ record: MellowsgramLocalMediaRecord) -> [String: Any] {
        var fields: [String: Any] = ["token": record.token, "kind": record.kind, "name": record.name,
            "mimeType": record.mimeType, "size": String(record.size)]
        if let width = record.width { fields["width"] = width }
        if let height = record.height { fields["height"] = height }
        if let duration = record.duration { fields["duration"] = duration }
        return fields
    }

    func begin(pluginId: String, kind: String, name: String) -> String? {
        guard Self.kinds.contains(kind), name == (name as NSString).lastPathComponent,
              !name.isEmpty, name.count <= 255 else { return nil }
        let ext = (name as NSString).pathExtension.lowercased()
        guard Self.validExtension(ext) else { return nil }
        let token = UUID().uuidString.lowercased()
        let folder = self.directory.appendingPathComponent("Staging", isDirectory: true).appendingPathComponent(token, isDirectory: true)
        let url = folder.appendingPathComponent("asset." + ext)
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.staged.values.filter({ $0.pluginId == pluginId }).count < 4,
              self.hasCapacity(pluginId: pluginId, additionalBytes: 0, additionalCount: 1) else { return nil }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
                try? FileManager.default.removeItem(at: folder)
                return nil
            }
            self.staged[token] = StagedFile(pluginId: pluginId, kind: kind, name: name, url: url, size: 0)
            return token
        } catch { return nil }
    }

    func append(token: String, pluginId: String, base64: String) -> Bool {
        guard base64.utf8.count <= 87_384, let data = Data(base64Encoded: base64),
              !data.isEmpty, data.count <= 65_536 else { return false }
        self.lock.lock()
        defer { self.lock.unlock() }
        guard var file = self.staged[token], file.pluginId == pluginId,
              file.size + Int64(data.count) <= Self.maxSize,
              self.hasCapacity(pluginId: pluginId, additionalBytes: Int64(data.count), additionalCount: 0) else { return false }
        do {
            let handle = try FileHandle(forWritingTo: file.url)
            defer { try? handle.close() }
            _ = try handle.seekToEnd()
            try handle.write(contentsOf: data)
            file.size += Int64(data.count)
            self.staged[token] = file
            return true
        } catch { return false }
    }

    private func take(token: String, pluginId: String) -> StagedFile? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.staged[token]?.pluginId == pluginId else { return nil }
        return self.staged.removeValue(forKey: token)
    }

    func cancel(token: String, pluginId: String) -> Bool {
        guard let file = self.take(token: token, pluginId: pluginId) else { return false }
        try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
        return true
    }

    func finish(token: String, pluginId: String) async throws -> [String: Any] {
        guard let file = self.take(token: token, pluginId: pluginId) else { throw CocoaError(.fileReadNoSuchFile) }
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        return try await self.importFile(file.url, kind: file.kind, pluginId: pluginId, name: file.name)
    }

    private func register(_ record: MellowsgramLocalMediaRecord) {
        self.lock.lock()
        self.records[record.token] = record
        self.lock.unlock()
    }

    // Telegram voice notes commonly use Opus in an Ogg container. Read page
    // granule positions without loading the audio into memory.
    private static func opusDuration(_ url: URL, size: Int64) -> Double? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        var offset: Int64 = 0
        var lastGranule: UInt64 = 0
        var preSkip: UInt16?
        var pages = 0
        do {
            while offset < size && pages < 1_000_000 {
                try file.seek(toOffset: UInt64(offset))
                guard let header = try file.read(upToCount: 27), header.count == 27,
                      Array(header.prefix(4)) == [79, 103, 103, 83], header[4] == 0,
                      let segments = try file.read(upToCount: Int(header[26])), segments.count == Int(header[26]) else { return nil }
                let length = segments.reduce(0) { $0 + Int($1) }
                if preSkip == nil {
                    guard length >= 19, let head = try file.read(upToCount: 19), head.count == 19,
                          Array(head.prefix(8)) == Array("OpusHead".utf8) else { return nil }
                    preSkip = UInt16(head[10]) | (UInt16(head[11]) << 8)
                }
                let granule = (0..<8).reduce(UInt64(0)) { $0 | (UInt64(header[6 + $1]) << (8 * $1)) }
                if granule != UInt64.max { lastGranule = max(lastGranule, granule) }
                offset += Int64(27 + segments.count + length)
                pages += 1
            }
        } catch { return nil }
        guard offset == size, let preSkip, lastGranule > UInt64(preSkip) else { return nil }
        let seconds = Double(lastGranule - UInt64(preSkip)) / 48_000
        return seconds <= 86_400 ? seconds : nil
    }

    func importFile(_ source: URL, kind: String, pluginId: String, name: String? = nil) async throws -> [String: Any] {
        guard Self.kinds.contains(kind) else { throw CocoaError(.fileReadUnsupportedScheme) }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size > 0, Int64(size) <= Self.maxSize else {
            throw CocoaError(.fileReadTooLarge)
        }
        guard let reservation = self.reserve(pluginId: pluginId, size: Int64(size)) else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        defer { self.releaseReservation(reservation) }
        let ext = source.pathExtension.lowercased()
        let fileExtension = Self.validExtension(ext) ? ext : "bin"
        let type = UTType(filenameExtension: fileExtension) ?? .data
        if kind == "photo" && !type.conforms(to: .image) { throw CocoaError(.fileReadCorruptFile) }
        if (kind == "video" || kind == "videoNote") && !type.conforms(to: .movie) { throw CocoaError(.fileReadCorruptFile) }
        let isOggVoice = kind == "voice" && ["ogg", "opus"].contains(fileExtension)
        if kind == "voice" && !isOggVoice && !type.conforms(to: .audio) { throw CocoaError(.fileReadCorruptFile) }
        let token = UUID().uuidString.lowercased()
        let folder = self.folder(token)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        var committed = false
        defer { if !committed { try? FileManager.default.removeItem(at: folder) } }
        let destination = folder.appendingPathComponent("asset." + fileExtension)
        try FileManager.default.copyItem(at: source, to: destination)

        var width: Int?
        var height: Int?
        var duration: Double?
        var hasPreview = false
        if kind == "photo" {
            guard let image = CGImageSourceCreateWithURL(destination as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any],
                  let w = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
                  let h = properties[kCGImagePropertyPixelHeight as String] as? NSNumber,
                  (1...8192).contains(w.intValue), (1...8192).contains(h.intValue),
                  Int64(w.intValue) * Int64(h.intValue) <= 16_777_216 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            width = w.intValue
            height = h.intValue
        } else if isOggVoice {
            guard let seconds = Self.opusDuration(destination, size: Int64(size)) else { throw CocoaError(.fileReadCorruptFile) }
            duration = seconds
        } else if kind == "video" || kind == "videoNote" || kind == "voice" {
            let asset = AVURLAsset(url: destination)
            let seconds = try await asset.load(.duration).seconds
            guard seconds.isFinite, seconds > 0, seconds <= 86_400 else { throw CocoaError(.fileReadCorruptFile) }
            duration = seconds
            if kind == "voice" {
                guard !(try await asset.loadTracks(withMediaType: .audio)).isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            } else {
                guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
                let size = try await track.load(.naturalSize)
                let transform = try await track.load(.preferredTransform)
                let rect = CGRect(origin: .zero, size: size).applying(transform).standardized
                guard rect.width.isFinite, rect.height.isFinite, (1...32768).contains(rect.width),
                      (1...32768).contains(rect.height) else { throw CocoaError(.fileReadCorruptFile) }
                width = Int(rect.width.rounded())
                height = Int(rect.height.rounded())
                if #available(iOS 16.0, *) {
                    let generator = AVAssetImageGenerator(asset: asset)
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = CGSize(width: 640, height: 640)
                    if let image = try? await generator.image(at: .zero).image {
                        let preview = folder.appendingPathComponent("preview.jpg")
                        if let output = CGImageDestinationCreateWithURL(preview as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
                            CGImageDestinationAddImage(output, image, nil)
                            hasPreview = CGImageDestinationFinalize(output)
                        }
                    }
                }
            }
        }
        let record = MellowsgramLocalMediaRecord(token: token, pluginId: pluginId, kind: kind,
            name: String((name ?? source.lastPathComponent).prefix(255)), fileExtension: fileExtension,
            mimeType: isOggVoice ? "audio/ogg" : (type.preferredMIMEType ?? "application/octet-stream"), size: Int64(size),
            width: width, height: height, duration: duration, hasPreview: hasPreview)
        try JSONEncoder().encode(record).write(to: folder.appendingPathComponent("record.json"), options: .atomic)
        self.register(record)
        committed = true
        return Self.publicFields(record)
    }

    func remove(token: String, pluginId: String) -> Bool {
        guard UUID(uuidString: token)?.uuidString.lowercased() == token else { return false }
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.records[token]?.pluginId == pluginId else { return false }
        do {
            try FileManager.default.removeItem(at: self.folder(token))
            self.records.removeValue(forKey: token)
            return true
        } catch { return false }
    }

    func cancelStaged(pluginId: String) {
        self.lock.lock()
        let tokens = self.staged.filter { $0.value.pluginId == pluginId }.map(\.key)
        self.lock.unlock()
        for token in tokens { _ = self.cancel(token: token, pluginId: pluginId) }
    }

    func removeAll(pluginId: String) {
        self.lock.lock()
        let tokens = self.records.values.filter { $0.pluginId == pluginId }.map(\.token)
        let stagedTokens = self.staged.filter { $0.value.pluginId == pluginId }.map(\.key)
        self.lock.unlock()
        for token in tokens { _ = self.remove(token: token, pluginId: pluginId) }
        for token in stagedTokens { _ = self.cancel(token: token, pluginId: pluginId) }
    }
}
