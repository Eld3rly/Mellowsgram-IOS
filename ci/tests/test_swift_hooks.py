"""CI integration test for the host SwiftSyntax instrumenter and hook runtime."""

import pathlib
import os
import re
import subprocess
import sys
import tempfile


FIXTURE = """
enum FixtureError: Error { case failed }
struct FixtureOptions: Codable, Equatable {
    var title: String
    var count: Int64
    var enabled: Bool
}
final class OpaqueFixture { let value: Int = 7 }
struct Message {
    let id: Int
    let text: String
}
struct EngineMessage: MellowsgramPluginSwiftBridgeValue {
    let id: Int
    let text: String
    init(id: Int, text: String) { self.id = id; self.text = text }
    init(_ message: Message) { self.init(id: message.id, text: message.text) }
    func _asMessage() -> Message { Message(id: id, text: text) }
    func pluginValue(in scope: MellowsgramPluginSwiftObjectScope) -> MellowsgramPluginNativeValue {
        scope.store(self, type: "EngineMessage", fields: ["id": id.pluginValue, "text": text.pluginValue])
    }
    static func fromPluginValue(_ value: MellowsgramPluginNativeValue, in scope: MellowsgramPluginSwiftObjectScope) -> EngineMessage? {
        guard let (original, fields) = scope.resolve(value, type: "EngineMessage", editable: ["text"], as: Self.self),
              let textValue = fields["text"], let text = String.fromPluginValue(textValue) else { return nil }
        return EngineMessage(id: original.id, text: text)
    }
}
class Base {
    func value(_ input: Int) -> Int { input }
}
final class Fixture: Base {
    var recorded = ""
    func calculate(_ value: Int) -> Int { value * 2 }
    static func label(_ value: String?) -> String { value ?? "empty" }
    func record(_ value: String) { recorded = value }
    func increment(_ value: inout Int) { value += 1 }
    func callback(_ action: @escaping () -> Void) { action() }
    func concurrent() async -> Int { 1 }
    func throwing() throws -> String { "ok" }
    func message(_ input: EngineMessage?) -> EngineMessage? { input }
    func raw(_ input: [String: [Message?]]) -> [String: [Message?]] { input }
    func messages(_ input: [String: [EngineMessage?]]) -> [String: [EngineMessage?]] { input }
    func genericSpelling(_ input: Dictionary<String, Array<Optional<EngineMessage>>>) -> Optional<EngineMessage> { input["x"]?.first ?? nil }
    func update(_ input: inout EngineMessage) { input = EngineMessage(id: input.id, text: input.text + "!") }
    func failingMessage() throws -> EngineMessage? { throw FixtureError.failed }
    func options(_ value: FixtureOptions) -> FixtureOptions { value }
    func optionList(_ value: [FixtureOptions?]) -> [FixtureOptions?] { value }
    func opaque(_ value: OpaqueFixture) -> OpaqueFixture { value }
    func generic<T>(_ value: T) -> T { value }
    override func value(_ input: Int) -> Int { super.value(input) + 1 }
}
"""

MAIN = """
import Foundation
import Dispatch
let registry = MellowsgramPluginHookRegistry.shared
let fixture = Fixture()
let selector = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("calculate__") }!.selector
let owner = "TelegramUI.Fixture"
registry.setExperimentalSwiftHooksEnabled(false)
let asyncSelector = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("concurrent__") }!.selector
let throwSelector = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("throwing__") }!.selector
registry.setExperimentalSwiftHooksEnabled(true)
_ = registry.register(pluginId: "a", className: owner, selector: asyncSelector, phase: .after) { _ in .result(.number(7)) }
_ = registry.register(pluginId: "a", className: owner, selector: throwSelector, phase: .after) { _ in .result(.string("changed")) }
registry.setExperimentalSwiftHooksEnabled(false)
let before = registry.register(pluginId: "a", className: owner, selector: selector, phase: .before) { _ in
    .arguments([.number(5)])
}
precondition(fixture.calculate(2) == 4)
registry.setExperimentalSwiftHooksEnabled(true)
let after = registry.register(pluginId: "b", className: owner, selector: selector, phase: .after) { context in
    precondition(context.result == .number(10))
    return .result(.number(11))
}
precondition(fixture.calculate(2) == 11)
registry.remove(before)
registry.remove(after)
let replace = registry.register(pluginId: "a", className: owner, selector: selector, phase: .replace) { _ in
    .result(.number(33))
}
precondition(fixture.calculate(2) == 33)
registry.remove(replace)
let invalid = registry.register(pluginId: "a", className: owner, selector: selector, phase: .replace) { _ in
    .result(.string("wrong type"))
}
precondition(fixture.calculate(2) == 4)
registry.remove(invalid)
precondition(Fixture.label(nil) == "empty")
precondition(Fixture.label("ok") == "ok")
fixture.record("saved")
precondition(fixture.recorded == "saved")
let increment = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("increment__") }!.selector
_ = registry.register(pluginId: "a", className: owner, selector: increment, phase: .before) { _ in .arguments([.number(10)]) }
_ = registry.register(pluginId: "a", className: owner, selector: increment, phase: .after) { context in
    precondition(context.arguments == [.number(11)])
    return .unchanged
}
var number = 1
fixture.increment(&number)
precondition(number == 11)
let generic = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("generic__") }!
precondition(!generic.canReplaceResult && generic.mutableArguments == [false])
_ = registry.register(pluginId: "a", className: owner, selector: generic.selector, phase: .after) { context in
    precondition(context.arguments == [.null] && context.result == .null)
    return .unchanged
}
var called = false
let callback = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("callback__") }!.selector
_ = registry.register(pluginId: "a", className: owner, selector: callback, phase: .before) { context in
    precondition(context.arguments == [.null])
    return .unchanged
}
fixture.callback { called = true }
precondition(called && fixture.generic("value") == "value")
let overrideSelector = MellowsgramGeneratedHookCatalog.entries.first { $0.className == owner && $0.selector.hasPrefix("value__") }!.selector
_ = registry.register(pluginId: "a", className: owner, selector: overrideSelector, phase: .after) { _ in .result(.number(99)) }
precondition(fixture.value(1) == 99)
// Scoped snapshots can be edited only with a valid reference and immutable id.
func edit(_ value: MellowsgramPluginNativeValue, _ key: String, _ replacement: MellowsgramPluginNativeValue) -> MellowsgramPluginNativeValue {
    guard case var .dictionary(fields) = value else { fatalError("Expected snapshot") }
    fields[key] = replacement
    return .dictionary(fields)
}
let scope = MellowsgramPluginSwiftObjectScope()
let snapshot = EngineMessage(id: 42, text: "hello").pluginValue(in: scope)
let edited = edit(snapshot, "text", .string("edited"))
precondition(EngineMessage.fromPluginValue(edited, in: scope)?.text == "edited")
precondition(EngineMessage.fromPluginValue(edit(edited, "id", .number(9)), in: scope) == nil)
precondition(EngineMessage.fromPluginValue(edit(edited, "$ref", .string("forged")), in: scope) == nil)
let otherScope = MellowsgramPluginSwiftObjectScope()
precondition(EngineMessage.fromPluginValue(edited, in: otherScope) == nil)
scope.close()
precondition(EngineMessage.fromPluginValue(edited, in: scope) == nil)
otherScope.close()

// Concrete Codable values can be edited without a dedicated adapter.
let optionsEntry = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("options__") }!
precondition(optionsEntry.canReplaceResult && optionsEntry.mutableArguments == [true])
let optionsToken = registry.register(pluginId: "a", className: owner, selector: optionsEntry.selector, phase: .before) { context in
    guard case let .dictionary(snapshot) = context.arguments[0],
          case let .dictionary(projection)? = snapshot["value"] else { return .unchanged }
    var changed = projection
    changed["title"] = .string("changed")
    return .arguments([edit(context.arguments[0], "value", .dictionary(changed))])
}
let options = FixtureOptions(title: "old", count: Int64.max, enabled: true)
let changedOptions = fixture.options(options)
precondition(changedOptions.title == "changed" && changedOptions.count == Int64.max && changedOptions.enabled)
registry.remove(optionsToken)
let listEntry = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("optionList__") }!
precondition(listEntry.canReplaceResult && listEntry.mutableArguments == [true])
let listToken = registry.register(pluginId: "a", className: owner, selector: listEntry.selector, phase: .after) { _ in .unchanged }
precondition(fixture.optionList([options, nil]) == [options, nil])
registry.remove(listToken)
let opaqueEntry = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("opaque__") }!
let opaque = OpaqueFixture()
let opaqueToken = registry.register(pluginId: "a", className: owner, selector: opaqueEntry.selector, phase: .after) { _ in .unchanged }
precondition(fixture.opaque(opaque) === opaque)
registry.remove(opaqueToken)
let dynamicScope = MellowsgramPluginSwiftObjectScope()
let projected = MellowsgramPluginSwiftDynamic.encode(options, in: dynamicScope)
precondition(MellowsgramPluginSwiftDynamic.decode(FixtureOptions.self, from: projected, in: dynamicScope) == options)
precondition(MellowsgramPluginSwiftDynamic.decode(FixtureOptions.self, from: edit(projected, "$ref", .string("forged")), in: dynamicScope) == nil)
let opaqueValue = MellowsgramPluginSwiftDynamic.encode(opaque, in: dynamicScope)
precondition(MellowsgramPluginSwiftDynamic.decode(OpaqueFixture.self, from: opaqueValue, in: dynamicScope) === opaque)
dynamicScope.close()
precondition(MellowsgramPluginSwiftDynamic.decode(OpaqueFixture.self, from: opaqueValue, in: dynamicScope) == nil)

let messageEntry = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("message__") }!
precondition(messageEntry.canReplaceResult && messageEntry.mutableArguments == [true] && messageEntry.requiresMessageRead && messageEntry.argumentLabels == ["_"])
let spelling = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("genericSpelling__") }!
precondition(spelling.canReplaceResult && spelling.mutableArguments == [true] && spelling.requiresMessageRead)
let messageToken = registry.register(pluginId: "a", className: owner, selector: messageEntry.selector, phase: .after) { context in
    guard let result = context.result, result != .null else { return .unchanged }
    return .result(edit(result, "text", .string("after")))
}
precondition(fixture.message(EngineMessage(id: 42, text: "hello"))?.text == "after")
precondition(fixture.message(nil) == nil)
registry.remove(messageToken)
let replaceMessage = registry.register(pluginId: "a", className: owner, selector: messageEntry.selector, phase: .replace) { context in
    .result(edit(context.arguments[0], "text", .string("replacement")))
}
precondition(fixture.message(EngineMessage(id: 42, text: "hello"))?.text == "replacement")
registry.remove(replaceMessage)
let invalidMessage = registry.register(pluginId: "a", className: owner, selector: messageEntry.selector, phase: .replace) { context in
    .result(edit(context.arguments[0], "id", .number(9)))
}
precondition(fixture.message(EngineMessage(id: 42, text: "original"))?.id == 42)
registry.remove(invalidMessage)
let beforeMessage = registry.register(pluginId: "a", className: owner, selector: messageEntry.selector, phase: .before) { context in
    .arguments([edit(context.arguments[0], "text", .string("before"))])
}
precondition(fixture.message(EngineMessage(id: 42, text: "hello"))?.text == "before")
registry.remove(beforeMessage)
let rawEntry = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("raw__") }!
precondition(rawEntry.canReplaceResult && rawEntry.requiresMessageRead)
let rawToken = registry.register(pluginId: "a", className: owner, selector: rawEntry.selector, phase: .after) { context in
    guard case let .dictionary(values)? = context.result,
          case let .array(items)? = values["key"] else { return .unchanged }
    return .result(.dictionary(["key": .array([edit(items[0], "text", .string("raw changed")), .null])]))
}
precondition(fixture.raw(["key": [Message(id: 1, text: "one"), nil]])["key"]?[0]?.text == "raw changed")
registry.remove(rawToken)
let arrayEntry = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("messages__") }!
precondition(arrayEntry.canReplaceResult && arrayEntry.requiresMessageRead)
let arrayToken = registry.register(pluginId: "a", className: owner, selector: arrayEntry.selector, phase: .after) { _ in .unchanged }
let list = fixture.messages(["key": [EngineMessage(id: 1, text: "one"), nil]])
precondition(list["key"]?[0]?.text == "one" && list["key"]?[1] == nil)
registry.remove(arrayToken)
let updateEntry = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("update__") }!
let updateToken = registry.register(pluginId: "a", className: owner, selector: updateEntry.selector, phase: .before) { context in
    .arguments([edit(context.arguments[0], "text", .string("changed"))])
}
var message = EngineMessage(id: 3, text: "old")
fixture.update(&message)
precondition(message.text == "changed!")
registry.remove(updateToken)
let failingEntry = MellowsgramGeneratedHookCatalog.entries.first { $0.selector.hasPrefix("failingMessage__") }!
let failingToken = registry.register(pluginId: "a", className: owner, selector: failingEntry.selector, phase: .after) { _ in .unchanged }
do { _ = try fixture.failingMessage(); fatalError("Expected error") } catch {}
registry.remove(failingToken)
Task {
    let value = await fixture.concurrent()
    precondition(value == 7)
    let text = try! fixture.throwing()
    precondition(text == "changed")
    registry.setExperimentalSwiftHooksEnabled(false)
    exit(0)
}
dispatchMain()
"""


def main():
    tool, swiftc = sys.argv[1:]
    root = pathlib.Path(__file__).resolve().parents[2]
    with tempfile.TemporaryDirectory() as directory:
        temp = pathlib.Path(directory)
        sources = temp / "sources"
        sources.mkdir()
        fixture = sources / "Fixture.swift"
        fixture.write_text(FIXTURE)
        catalog = temp / "Catalog.swift"
        report = temp / "report.json"
        subprocess.run([tool, str(sources), str(catalog), str(report)], check=True)
        generated = fixture.read_text()
        assert "__mellowsgramOriginal_" in generated
        assert "defer { value = __mgArg0 }" in generated
        assert "defer { __mgScope.close() }" in generated
        entries = catalog.read_text()
        assert re.search(r'calculate__[0-9a-f]+', entries)
        assert re.search(r'generic__[0-9a-f]+', entries)
        # Compile and exercise the real runtime together with generated wrappers.
        fixture.write_text(generated.replace("import MellowsgramPlugins\n", "", 1).replace("import TelegramCore\n", "", 1))
        catalog.write_text(entries.replace("import MellowsgramPlugins\n", "", 1))
        main_file = temp / "main.swift"
        main_file.write_text(MAIN)
        plugin = root / "submodules/MellowsgramPlugins/Sources"
        executable = temp / "hook-test"
        if os.environ.get("MELLOWGRAM_PORTABLE_TEST") == "1":
            # Use the production hook registry and value enum without the
            # Objective-C/JavaScriptCore-only broker on Linux.
            native = (plugin / "PluginNative.swift").read_text()
            value = native[native.index("public enum MellowsgramPluginNativeValue:"):native.index("public enum MellowsgramPluginValueCodec {")]
            registry = native[native.index("public enum MellowsgramPluginHookPhase:"):native.index("public final class MellowsgramPluginNativeBroker")]
            portable = temp / "PluginHookCore.swift"
            portable.write_text("import Foundation\n" + value + registry)
            native_source = portable
            flags = []
        else:
            native_source = plugin / "PluginNative.swift"
            flags = ["-sdk", os.environ["MELLOWGRAM_HOST_SDK"], "-target", "arm64-apple-macosx15.0", "-framework", "JavaScriptCore"]
        subprocess.run(
            [swiftc, *flags, str(native_source), str(plugin / "PluginSwiftHooks.swift"), str(plugin / "PluginSwiftDynamicValues.swift"),
             str(fixture), str(catalog), str(main_file), "-o", str(executable)],
            check=True,
        )
        subprocess.run([str(executable)], check=True)


if __name__ == "__main__":
    main()
