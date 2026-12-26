import Foundation
import SwiftParser
import SwiftSyntax

// This tool runs on the macOS CI host before Bazel reads TelegramUI's sources.
// It only rewrites concrete, statically typed member functions. Unknown syntax
// is left untouched and counted in the report.
private struct Edit {
    let start: Int
    let end: Int
    let text: String
}

private struct Descriptor {
    let className: String
    let selector: String
    let arguments: [String]
    let argumentLabels: [String]
    let result: String
    let mutableArguments: [Bool]
    let canReplaceResult: Bool
    let requiresMessageRead: Bool
}

private func stableHash(_ text: String) -> String {
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in text.utf8 {
        hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
    }
    return String(hash, radix: 16)
}

private func identifier(_ text: String) -> Bool {
    let value = text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{60}"))
    return value.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil && value != "_"
}

// Split only at a top-level dictionary separator.
private func dictionaryParts(_ value: String) -> (String, String)? {
    var depth = 0
    for index in value.indices {
        switch value[index] {
        case "[", "<", "(": depth += 1
        case "]", ">", ")": depth -= 1
        case ":" where depth == 0:
            return (String(value[..<index]), String(value[value.index(after: index)...]))
        default: break
        }
    }
    return nil
}

// Normalize the standard generic spellings as well as ? and [] for catalog
// classification. The generated Swift retains the original type spelling.
private func normalizedType(_ source: String) -> String {
    let type = source.filter { !$0.isWhitespace }
    if type.hasSuffix("?") { return normalizedType(String(type.dropLast())) + "?" }
    if type.hasPrefix("["), type.hasSuffix("]") {
        let inner = String(type.dropFirst().dropLast())
        if let (key, value) = dictionaryParts(inner) { return "[" + key + ":" + normalizedType(value) + "]" }
        return "[" + normalizedType(inner) + "]"
    }
    for prefix in ["Optional<", "Swift.Optional<", "Array<", "Swift.Array<", "Dictionary<", "Swift.Dictionary<"] {
        guard type.hasPrefix(prefix), type.hasSuffix(">") else { continue }
        let inner = String(type.dropFirst(prefix.count).dropLast())
        if prefix.contains("Optional") { return normalizedType(inner) + "?" }
        if prefix.contains("Array") { return "[" + normalizedType(inner) + "]" }
        // A dictionary's key is String for the supported bridge.
        guard inner.hasPrefix("String,") else { return type }
        return "[String:" + normalizedType(String(inner.dropFirst(7))) + "]"
    }
    return type
}

// These types have explicit, statically typed adapters in TelegramUI. Aliases
// resolve to the same conformances. No Swift ABI or memory inspection is used.
private let objectTypes: Set<String> = [
    "Message", "Postbox.Message", "EngineMessage", "TelegramCore.EngineMessage",
    "MessageId", "Postbox.MessageId", "EngineMessage.Id",
    "MessageIndex", "Postbox.MessageIndex", "EngineMessage.Index",
    "PeerId", "Postbox.PeerId", "EnginePeer.Id",
    "EnginePeer", "TelegramCore.EnginePeer"
]

private func supportedType(_ source: String) -> Bool {
    let type = normalizedType(source)
    if type.hasSuffix("?") { return supportedType(String(type.dropLast())) }
    if type.hasPrefix("["), type.hasSuffix("]") {
        let inner = String(type.dropFirst().dropLast())
        if let (key, value) = dictionaryParts(inner) {
            return key == "String" && supportedType(value)
        }
        return supportedType(inner)
    }
    return objectTypes.contains(type) || ["String", "Bool", "Int", "Int32", "Int64", "UInt", "UInt32", "UInt64", "Double", "Float", "Data"].contains(type)
}

// Only concrete value spellings are sent to the dynamic bridge. Closures,
// existentials, pointers and metatypes stay on the original Swift path.
private func dynamicType(_ source: String, genericNames: Set<String>) -> Bool {
    guard !source.contains("any "), !source.contains("some "), !source.contains("@"), !source.contains("->"), !source.contains("&"), !source.contains("~") else { return false }
    let type = normalizedType(source)
    guard !type.isEmpty, type.count <= 256,
          type.range(of: #"^[A-Za-z_][A-Za-z0-9_.,<>\[\]?:]*$"#, options: .regularExpression) != nil ||
            (type.hasPrefix("[") && type.hasSuffix("]") && type.range(of: #"^[A-Za-z0-9_.,<>\[\]?:]+$"#, options: .regularExpression) != nil) else { return false }
    let tokens = type.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "_" }).map(String.init)
    let forbidden: Set<String> = ["Any", "AnyObject", "Self", "Void", "Never", "Type", "Protocol", "OpaquePointer", "Unmanaged", "Selector", "UnsafePointer", "UnsafeMutablePointer", "UnsafeRawPointer", "UnsafeMutableRawPointer", "UnsafeBufferPointer", "UnsafeMutableBufferPointer", "UnsafeRawBufferPointer", "UnsafeMutableRawBufferPointer"]
    return !tokens.contains(where: { forbidden.contains($0) || genericNames.contains($0) || $0.hasPrefix("Unsafe") })
}

private func containsObjectType(_ source: String) -> Bool {
    let type = normalizedType(source)
    if type.hasSuffix("?") { return containsObjectType(String(type.dropLast())) }
    if type.hasPrefix("["), type.hasSuffix("]") {
        let inner = String(type.dropFirst().dropLast())
        if let (_, value) = dictionaryParts(inner) { return containsObjectType(value) }
        return containsObjectType(inner)
    }
    return objectTypes.contains(type)
}

// Raw Postbox messages are passed through EngineMessage so generated UI code
// never needs a new Postbox import. Collections retain their Swift shape.
private func bridgeType(_ source: String) -> String {
    let type = normalizedType(source)
    if type == "Message" || type == "Postbox.Message" { return "EngineMessage" }
    if type.hasSuffix("?") { return bridgeType(String(type.dropLast())) + "?" }
    if type.hasPrefix("["), type.hasSuffix("]") {
        let inner = String(type.dropFirst().dropLast())
        if let (key, value) = dictionaryParts(inner) { return "[" + key + ":" + bridgeType(value) + "]" }
        return "[" + bridgeType(inner) + "]"
    }
    return type
}

private func convertRawMessage(_ source: String, expression: String, toBridge: Bool) -> String {
    let type = normalizedType(source)
    if type == "Message" || type == "Postbox.Message" {
        return toBridge ? "EngineMessage(\(expression))" : "(\(expression))._asMessage()"
    }
    let elementType: String
    let operation: String
    if type.hasSuffix("?") {
        elementType = String(type.dropLast())
        operation = "map"
    } else if type.hasPrefix("["), type.hasSuffix("]") {
        let inner = String(type.dropFirst().dropLast())
        if let (_, value) = dictionaryParts(inner) {
            elementType = value
            operation = "mapValues"
        } else {
            elementType = inner
            operation = "map"
        }
    } else {
        return expression
    }
    let element = convertRawMessage(elementType, expression: "__mgElement", toBridge: toBridge)
    guard element != "__mgElement" else { return expression }
    return "(\(expression)).\(operation)({ __mgElement in \(element) })"
}

private func encodeExpression(_ type: String, _ expression: String) -> String {
    if !supportedType(type) { return "MellowsgramPluginSwiftDynamic.encode(\(expression), in: __mgScope)" }
    let value = convertRawMessage(type, expression: expression, toBridge: true)
    return "(\(value)).pluginValue(in: __mgScope)"
}

private func decodeExpression(_ type: String, _ expression: String) -> String {
    if !supportedType(type) { return "MellowsgramPluginSwiftDynamic.decode((\(type)).self, from: \(expression), in: __mgScope)" }
    let converted = convertRawMessage(type, expression: "__mgDecodedValue", toBridge: false)
    if converted == "__mgDecodedValue" {
        return "(\(type)).fromPluginValue(\(expression), in: __mgScope)"
    }
    return "(\(bridgeType(type))).fromPluginValue(\(expression), in: __mgScope).map({ __mgDecodedValue in \(converted) })"
}

private func quoted(_ value: String) -> String {
    return String(reflecting: value)
}

private func ownerName(_ node: FunctionDeclSyntax) -> String? {
    var names: [String] = []
    var parent = node.parent
    while let current = parent {
        if current.is(ActorDeclSyntax.self) || current.is(FunctionDeclSyntax.self) { return nil }
        if let type = current.as(ClassDeclSyntax.self) { names.append(type.name.text) }
        if let type = current.as(StructDeclSyntax.self) { names.append(type.name.text) }
        if let type = current.as(EnumDeclSyntax.self) { names.append(type.name.text) }
        if let type = current.as(ExtensionDeclSyntax.self) { names.append(type.extendedType.trimmedDescription) }
        parent = current.parent
    }
    guard !names.isEmpty else { return nil }
    let name = names.reversed().joined(separator: ".")
    guard name.split(separator: ".").allSatisfy({ identifier(String($0)) }) else { return nil }
    return "TelegramUI." + name
}

private final class Instrumenter: SyntaxVisitor {
    let source: String
    let path: String
    var edits: [Edit] = []
    var descriptors: [Descriptor] = []
    var skipped = 0
    var needsCoreImport = false

    init(source: String, path: String) {
        self.source = source
        self.path = path
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        defer { skipped += 1 }
        guard node.parent?.is(MemberBlockItemSyntax.self) == true,
              let owner = ownerName(node), let body = node.body,
              node.attributes.isEmpty,
              identifier(node.name.text), node.name.text.count < 90 else { return .skipChildren }
        let effects = node.signature.effectSpecifiers
        let asyncSpecifier = effects?.asyncSpecifier?.text
        let throwsSpecifier = effects?.throwsClause?.throwsSpecifier.text
        guard asyncSpecifier == nil || asyncSpecifier == "async",
              throwsSpecifier == nil || throwsSpecifier == "throws",
              !node.trimmedDescription.contains("each ") else { return .skipChildren }
        let modifiers = node.modifiers.map { $0.name.text }
        let allowed: Set<String> = ["public", "internal", "private", "fileprivate", "package", "static", "final", "override"]
        guard modifiers.allSatisfy({ allowed.contains($0) }) else { return .skipChildren }
        let bodyText = body.trimmedDescription
        guard !["#function", "#line", "#column", "#file", "#sourceLocation"].contains(where: { bodyText.contains($0) }) else {
            return .skipChildren
        }
        let parameters = Array(node.signature.parameterClause.parameters)
        let genericNames = Set(node.genericParameterClause?.parameters.map { $0.name.text } ?? [])
        var locals: [String] = []
        var labels: [String] = []
        var types: [String] = []
        var inouts: [Bool] = []
        var mutable: [Bool] = []
        for parameter in parameters {
            let local = (parameter.secondName ?? parameter.firstName).trimmedDescription
            let label = parameter.firstName.trimmedDescription
            var type = parameter.type.trimmedDescription
            let declaration = parameter.trimmedDescription.components(separatedBy: "=")[0]
            let modifiers = parameter.modifiers.map { $0.name.text }
            let inoutParameter = type.hasPrefix("inout ") || modifiers.contains("inout")
            if type.hasPrefix("inout ") { type = String(type.dropFirst(6)) }
            let safeAttributes = declaration.replacingOccurrences(of: "@escaping", with: "").replacingOccurrences(of: "@Sendable", with: "")
            guard identifier(local), (label == "_" || identifier(label)), parameter.ellipsis == nil,
                  !safeAttributes.contains("@"), !declaration.contains("isolated"),
                  !declaration.contains("borrowing"), !declaration.contains("consuming"),
                  modifiers.allSatisfy({ $0 == "inout" }) else { return .skipChildren }
            locals.append(local)
            labels.append(label)
            types.append(type)
            inouts.append(inoutParameter)
            mutable.append(supportedType(type) || dynamicType(type, genericNames: genericNames))
        }
        let result = node.signature.returnClause?.type.trimmedDescription ?? "Void"
        guard result != "Never", !result.contains("some ") else { return .skipChildren }
        let isVoid = result == "Void" || result == "()"
        let canReplaceResult = isVoid || supportedType(result) || dynamicType(result, genericNames: genericNames)
        if (types + [result]).contains(where: { convertRawMessage($0, expression: "__mgElement", toBridge: true) != "__mgElement" }) {
            needsCoreImport = true
        }
        let generic = node.genericParameterClause?.trimmedDescription ?? ""
        let whereClause = node.genericWhereClause?.trimmedDescription ?? ""
        let parametersKey = parameters.indices.map { labels[$0] + ":" + (inouts[$0] ? "inout " : "") + types[$0] }.joined(separator: ",")
        let signature = "\(path)|\(owner)|\(modifiers.contains("static"))|\(node.name.text)\(generic)|\(parametersKey)|\(result)|\(whereClause)"
        let hash = stableHash(signature)
        let name = node.name.text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{60}"))
        let selector = "\(name)__\(hash)"
        let helper = "__mellowsgramOriginal_\(hash)"
        func call(_ arguments: [String]) -> String {
            let args = parameters.indices.map { index in
                let value = (inouts[index] ? "&" : "") + arguments[index]
                return labels[index] == "_" ? value : "\(labels[index]): \(value)"
            }.joined(separator: ", ")
            return "self.\(helper)(\(args))"
        }
        let encoded = parameters.indices.map { mutable[$0] ? encodeExpression(types[$0], locals[$0]) : ".null" }.joined(separator: ", ")
        let names = parameters.indices.map { mutable[$0] ? "__mgArg\($0)" : locals[$0] }
        let afterArgs = parameters.indices.map { mutable[$0] ? encodeExpression(types[$0], names[$0]) : ".null" }.joined(separator: ", ")
        let prefix = (throwsSpecifier != nil ? "try " : "") + (asyncSpecifier != nil ? "await " : "")
        var decode = ""
        for index in parameters.indices where mutable[index] {
            let name = names[index]
            let local = locals[index]
            decode += """
                var \(name): \(types[index]) = \(local)
                if __mgState.arguments.indices.contains(\(index)), let __mgDecoded = \(decodeExpression(types[index], "__mgState.arguments[\(index)]")) {
                    \(name) = __mgDecoded
                }
            """
            decode += "\n"
            if inouts[index] { decode += "    defer { \(local) = \(name) }\n" }
        }
        let finishArguments = ", arguments: [\(afterArgs)]"
        let replacement: String
        let finish: String
        if isVoid {
            replacement = """
                if case .null? = __mgState.replacement {
                    _ = MellowsgramPluginHookRegistry.shared.finish(__mgState, result: .null\(finishArguments))
                    return
                }
            """
            finish = """
                \(prefix)\(call(names))
                _ = MellowsgramPluginHookRegistry.shared.finish(__mgState, result: .null\(finishArguments))
            """
        } else if canReplaceResult {
            replacement = """
                if let __mgReplacement = __mgState.replacement, let __mgValue = \(decodeExpression(result, "__mgReplacement")) {
                    let __mgFinal = MellowsgramPluginHookRegistry.shared.finish(__mgState, result: \(encodeExpression(result, "__mgValue"))\(finishArguments))
                    return \(decodeExpression(result, "__mgFinal")) ?? __mgValue
                }
            """
            finish = """
                let __mgValue: \(result) = \(prefix)\(call(names))
                let __mgFinal = MellowsgramPluginHookRegistry.shared.finish(__mgState, result: \(encodeExpression(result, "__mgValue"))\(finishArguments))
                return \(decodeExpression(result, "__mgFinal")) ?? __mgValue
            """
        } else {
            replacement = ""
            finish = """
                let __mgValue: \(result) = \(prefix)\(call(names))
                _ = MellowsgramPluginHookRegistry.shared.finish(__mgState, result: .null\(finishArguments))
                return __mgValue
            """
        }
        let wrapper = """
        {
            guard MellowsgramPluginHookRegistry.shared.hasHooks(className: \(quoted(owner)), selector: \(quoted(selector))) else {
                return \(prefix)\(call(locals))
            }
            let __mgScope = MellowsgramPluginSwiftObjectScope()
            defer { __mgScope.close() }
            let __mgState = MellowsgramPluginHookRegistry.shared.begin(className: \(quoted(owner)), selector: \(quoted(selector)), arguments: [\(encoded)])
            \(decode)
            \(replacement)
            \(finish)
        }

        private \(modifiers.contains("static") ? "static " : "")func \(helper)\(generic)\(node.signature.trimmedDescription) \(whereClause) \(bodyText)
        """
        edits.append(Edit(start: body.positionAfterSkippingLeadingTrivia.utf8Offset, end: body.endPositionBeforeTrailingTrivia.utf8Offset, text: wrapper))
        descriptors.append(Descriptor(className: owner, selector: selector, arguments: types, argumentLabels: labels, result: result, mutableArguments: mutable, canReplaceResult: canReplaceResult, requiresMessageRead: (types + [result]).contains(where: { containsObjectType($0) || (!supportedType($0) && dynamicType($0, genericNames: genericNames)) })))
        skipped -= 1
        return .skipChildren
    }

    func rewritten() -> String {
        var bytes = Array(source.utf8)
        for edit in edits.sorted(by: { $0.start > $1.start }) {
            bytes.replaceSubrange(edit.start..<edit.end, with: edit.text.utf8)
        }
        let output = String(decoding: bytes, as: UTF8.self)
        if edits.isEmpty { return output }
        let pluginImport = source.contains("import MellowsgramPlugins") ? "" : "import MellowsgramPlugins\n"
        let coreImport = needsCoreImport && !source.contains("import TelegramCore") ? "import TelegramCore\n" : ""
        return pluginImport + coreImport + output
    }
}

private func writeCatalog(_ entries: [Descriptor], to url: URL) throws {
    let sorted = entries.sorted { ($0.className, $0.selector) < ($1.className, $1.selector) }
    var output = "import MellowsgramPlugins\n\nenum MellowsgramGeneratedHookCatalog {\n"
    output += "    static var entries: [MellowsgramPluginHookDescriptor] {\n        var result: [MellowsgramPluginHookDescriptor] = []\n"
    let chunks = stride(from: 0, to: sorted.count, by: 100).map { $0 }
    for start in chunks { output += "        result.append(contentsOf: part\(start)())\n" }
    output += "        return result\n    }\n"
    for start in chunks {
        output += "    private static func part\(start)() -> [MellowsgramPluginHookDescriptor] {\n        [\n"
        for entry in sorted[start..<min(start + 100, sorted.count)] {
            let args = entry.arguments.map(quoted).joined(separator: ", ")
            let labels = entry.argumentLabels.map(quoted).joined(separator: ", ")
            let mutable = entry.mutableArguments.map { $0 ? "true" : "false" }.joined(separator: ", ")
            output += "            .init(className: \(quoted(entry.className)), selector: \(quoted(entry.selector)), arguments: [\(args)], argumentLabels: [\(labels)], result: \(quoted(entry.result)), mutableArguments: [\(mutable)], canReplaceResult: \(entry.canReplaceResult), requiresMessageRead: \(entry.requiresMessageRead)),\n"
        }
        output += "        ]\n    }\n"
    }
    output += "}\n"
    try output.write(to: url, atomically: true, encoding: .utf8)
}

let args = CommandLine.arguments
guard args.count == 4 else {
    fputs("Usage: instrument <TelegramUI/Sources> <catalog.swift> <report.json>\n", stderr)
    exit(2)
}
do {
    let root = URL(fileURLWithPath: args[1], isDirectory: true).standardizedFileURL
    let catalog = URL(fileURLWithPath: args[2]).standardizedFileURL
    let report = URL(fileURLWithPath: args[3])
    guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else {
        throw CocoaError(.fileReadNoSuchFile)
    }
    var entries: [Descriptor] = []
    var skipped = 0
    var changed = 0
    for case let file as URL in files where file.pathExtension == "swift" && file.standardizedFileURL != catalog
        && file.lastPathComponent != "MellowsgramSwiftHookValues.swift" {
        let source = try String(contentsOf: file, encoding: .utf8)
        let path = String(file.path.dropFirst(root.path.count))
        let visitor = Instrumenter(source: source, path: path)
        visitor.walk(Parser.parse(source: source))
        if !visitor.edits.isEmpty {
            try visitor.rewritten().write(to: file, atomically: true, encoding: .utf8)
            changed += 1
        }
        entries.append(contentsOf: visitor.descriptors)
        skipped += visitor.skipped
    }
    try writeCatalog(entries, to: catalog)
    let stats: [String: Int] = ["instrumentedMethods": entries.count, "skippedMethods": skipped, "changedFiles": changed]
    try JSONSerialization.data(withJSONObject: stats, options: [.prettyPrinted, .sortedKeys]).write(to: report)
    print(stats)
} catch {
    fputs("Instrumentation failed: \(error)\n", stderr)
    exit(1)
}
