import AppKit
import Darwin
import Foundation
import Testing

private func configureIsolatedXDG() -> URL {
    let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("iconkeep-tests-\(UUID().uuidString)", isDirectory: true)
    let dirs = [
        ("XDG_CONFIG_HOME", base.appendingPathComponent("config")),
        ("XDG_DATA_HOME", base.appendingPathComponent("data")),
        ("XDG_STATE_HOME", base.appendingPathComponent("state")),
        ("XDG_CACHE_HOME", base.appendingPathComponent("cache")),
        ("XDG_RUNTIME_DIR", base.appendingPathComponent("runtime"))
    ]
    for (envKey, dirURL) in dirs {
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        setenv(envKey, dirURL.path, 1)
    }
    return base
}

@main
enum IconKeepTestRunner {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.contains("--help") || arguments.contains("-h") {
            print("Usage: IconKeepTestRunner [swift-testing options]")
            Foundation.exit(0)
        }
        let sandbox = configureIsolatedXDG()
        _ = await MainActor.run {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
        let status = await Testing.__swiftPMEntryPoint() as Int32
        try? FileManager.default.removeItem(at: sandbox)
        Foundation.exit(status)
    }
}
