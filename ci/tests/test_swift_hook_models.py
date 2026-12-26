"""Compile the production model adapters against a small portable TelegramCore surface."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def main():
    swiftc = sys.argv[1]
    root = Path(__file__).resolve().parents[2]
    models = root / "ci/tests/swift_hook_models"
    plugins = root / "submodules/MellowsgramPlugins/Sources"
    adapter = root / "submodules/TelegramUI/Sources/MellowsgramSwiftHookValues.swift"
    with tempfile.TemporaryDirectory() as directory:
        temp = Path(directory)
        native = (plugins / "PluginNative.swift").read_text()
        value = native[native.index("public enum MellowsgramPluginNativeValue:"):native.index("public enum MellowsgramPluginValueCodec {")]
        registry = native[native.index("public enum MellowsgramPluginHookPhase:"):native.index("public final class MellowsgramPluginNativeBroker")]
        core = temp / "PluginHookCore.swift"
        core.write_text("import Foundation\n" + value + registry)
        for name, sources in [
            ("TelegramCore", [models / "TelegramCore.swift"]),
            ("MellowsgramPlugins", [core, plugins / "PluginSwiftHooks.swift", plugins / "PluginSwiftDynamicValues.swift"]),
        ]:
            subprocess.run(
                [swiftc, "-emit-module", "-emit-library", "-module-name", name,
                 *map(str, sources), "-o", str(temp / f"lib{name}.so")], cwd=temp, check=True,
            )
        executable = temp / "model-test"
        subprocess.run(
            [swiftc, "-I", str(temp), "-L", str(temp), "-lTelegramCore", "-lMellowsgramPlugins",
             "-Xlinker", "-rpath", "-Xlinker", str(temp), str(adapter), str(models / "main.swift"),
             "-o", str(executable)], check=True,
        )
        subprocess.run([str(executable)], check=True)


if __name__ == "__main__":
    main()
