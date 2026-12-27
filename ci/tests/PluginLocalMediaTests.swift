import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

private enum TestFailure: Error {
    case failed(String)
}

private func check(_ condition: Bool, _ message: String) throws {
    if !condition { throw TestFailure.failed(message) }
}

@main
struct PluginLocalMediaTests {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MellowsgramPluginLocalMediaStore(directory: root)
        let plugin = "test.owner"
        let other = "test.other"

        try check(store.begin(pluginId: plugin, kind: "document", name: "../escape.txt") == nil, "path traversal")
        try check(store.begin(pluginId: plugin, kind: "unknown", name: "file.txt") == nil, "invalid kind")
        guard let staging = store.begin(pluginId: plugin, kind: "document", name: "note.txt") else {
            throw TestFailure.failed("begin")
        }
        let data = Data("local document".utf8)
        try check(!store.append(token: staging, pluginId: other, base64: data.base64EncodedString()), "foreign append")
        try check(!store.append(token: staging, pluginId: plugin, base64: "!!!"), "invalid base64")
        try check(store.append(token: staging, pluginId: plugin, base64: data.base64EncodedString()), "append")
        let document = try await store.finish(token: staging, pluginId: plugin)
        guard let token = document["token"] as? String else { throw TestFailure.failed("token") }
        try check(store.resolve(token: token, pluginId: other) == nil, "foreign resolve")
        try check(!store.remove(token: token, pluginId: other), "foreign remove")
        guard let local = store.resolve(token: token, pluginId: plugin) else { throw TestFailure.failed("resolve") }
        try check(try Data(contentsOf: local.fileURL) == data, "document contents")

        let imageURL = root.appendingPathComponent("photo.png")
        guard let context = CGContext(data: nil, width: 2, height: 3, bitsPerComponent: 8, bytesPerRow: 8,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(imageURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw TestFailure.failed("image fixture")
        }
        CGImageDestinationAddImage(destination, image, nil)
        try check(CGImageDestinationFinalize(destination), "write image")
        let photo = try await store.importFile(imageURL, kind: "photo", pluginId: plugin)
        try check(photo["width"] as? Int == 2 && photo["height"] as? Int == 3, "photo dimensions")
        let reopened = MellowsgramPluginLocalMediaStore(directory: root)
        try check(reopened.list(pluginId: plugin).count == 2, "persistence")
        try check(reopened.list(pluginId: other).isEmpty, "foreign list")
        reopened.removeAll(pluginId: plugin)
        try check(reopened.list(pluginId: plugin).isEmpty, "uninstall cleanup")
        print("Plugin local media tests passed")
    }
}
