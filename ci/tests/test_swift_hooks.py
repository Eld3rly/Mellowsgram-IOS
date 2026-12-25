"""CI integration test for the host SwiftSyntax instrumenter and hook runtime."""

import pathlib
import os
import re
import subprocess
import sys
import tempfile


FIXTURE = """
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
    func generic<T>(_ value: T) -> T { value }
    override func value(_ input: Int) -> Int { super.value(input) + 1 }
}
"""

MAIN = """
import Foundation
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
Task {
    let value = await fixture.concurrent()
    precondition(value == 7)
    let text = try! fixture.throwing()
    precondition(text == "changed")
    registry.setExperimentalSwiftHooksEnabled(false)
    exit(0)
}
dispatchMain()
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
registry.setExperimentalSwiftHooksEnabled(false)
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
        entries = catalog.read_text()
        assert re.search(r'calculate__[0-9a-f]+', entries)
        assert re.search(r'generic__[0-9a-f]+', entries)
        # Compile and exercise the real runtime together with generated wrappers.
        fixture.write_text(generated.replace("import MellowsgramPlugins\n", "", 1))
        catalog.write_text(entries.replace("import MellowsgramPlugins\n", "", 1))
        main_file = temp / "main.swift"
        main_file.write_text(MAIN)
        plugin = root / "submodules/MellowsgramPlugins/Sources"
        executable = temp / "hook-test"
        subprocess.run(
            [swiftc, "-sdk", os.environ["MELLOWGRAM_HOST_SDK"], "-target", "arm64-apple-macosx15.0",
             str(plugin / "PluginNative.swift"), str(plugin / "PluginSwiftHooks.swift"),
             str(fixture), str(catalog), str(main_file), "-framework", "JavaScriptCore", "-o", str(executable)],
            check=True,
        )
        subprocess.run([str(executable)], check=True)


if __name__ == "__main__":
    main()
