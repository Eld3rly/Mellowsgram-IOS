load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "MellowsgramPlugins",
    module_name = "MellowsgramPlugins",
    srcs = glob(["Sources/**/*.swift"]),
    copts = ["-warnings-as-errors"],
    linkopts = ["-framework", "JavaScriptCore"],
    deps = [
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
        "//submodules/CrashReporting:CrashReporting",
    ],
    visibility = [
        "//submodules/SettingsUI:__pkg__",
        "//submodules/TelegramUI:__pkg__",
        "//submodules/TelegramUI/Components/Chat/ChatMessageDateAndStatusNode:__pkg__",
    ],
)
