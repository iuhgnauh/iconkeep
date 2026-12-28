import Darwin
import Foundation

public enum AppIdentity {
    public static let appName = "IconKeep"
    public static let cliName = "iconkeep"
    public static let bundleIdentifier = "io.github.iuhgnauh.iconkeep"
    public static let version = "0.0.1"
}

public struct XDGPaths: Sendable {
    public static let shared = XDGPaths()

    public let configDir: URL
    public let dataDir: URL
    public let stateDir: URL
    public let cacheDir: URL
    public let runtimeDir: URL

    public let appName = "iconkeep"

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser

        func resolveXDG(_ key: String, fallbackSubpath: String) -> URL {
            if let env = environment[key], !env.isEmpty {
                return URL(fileURLWithPath: env, isDirectory: true)
                    .appendingPathComponent("iconkeep", isDirectory: true)
            }
            return home.appendingPathComponent(fallbackSubpath, isDirectory: true)
                .appendingPathComponent("iconkeep", isDirectory: true)
        }

        self.configDir = resolveXDG("XDG_CONFIG_HOME", fallbackSubpath: ".config")
        self.dataDir = resolveXDG("XDG_DATA_HOME", fallbackSubpath: ".local/share")
        self.stateDir = resolveXDG("XDG_STATE_HOME", fallbackSubpath: ".local/state")
        self.cacheDir = resolveXDG("XDG_CACHE_HOME", fallbackSubpath: ".cache")

        if let xdgRuntime = environment["XDG_RUNTIME_DIR"], !xdgRuntime.isEmpty {
            self.runtimeDir = URL(fileURLWithPath: xdgRuntime, isDirectory: true)
                .appendingPathComponent("iconkeep", isDirectory: true)
        } else {
            self.runtimeDir = Self.darwinUserTempDirectory()
                .appendingPathComponent("iconkeep", isDirectory: true)
        }
    }

    public init(
        configDir: URL,
        dataDir: URL,
        stateDir: URL,
        cacheDir: URL,
        runtimeDir: URL
    ) {
        self.configDir = configDir
        self.dataDir = dataDir
        self.stateDir = stateDir
        self.cacheDir = cacheDir
        self.runtimeDir = runtimeDir
    }

    private static func darwinUserTempDirectory() -> URL {
        let len = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        if len > 0 {
            var buf = [CChar](repeating: 0, count: len)
            if confstr(_CS_DARWIN_USER_TEMP_DIR, &buf, len) > 0 {
                let decoded = buf.withUnsafeBufferPointer { ptr -> String? in
                    guard let base = ptr.baseAddress else { return nil }
                    return String(validatingCString: base)
                }
                if let path = decoded, !path.isEmpty {
                    return URL(fileURLWithPath: path, isDirectory: true)
                }
            }
        }
        return URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    }

    public var configFile: URL {
        configDir.appendingPathComponent("config.json", isDirectory: false)
    }

    public var stateFile: URL {
        stateDir.appendingPathComponent("state.json", isDirectory: false)
    }

    public var iconsDir: URL {
        dataDir.appendingPathComponent("icons", isDirectory: true)
    }

    public var rpcSocketURL: URL {
        runtimeDir.appendingPathComponent("iconkeep.sock", isDirectory: false)
    }

    public var defaultCliInstallURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".local/bin/iconkeep", isDirectory: false)
    }

    public func ensureDirectoriesExist() throws {
        let fm = FileManager.default
        for dir in [configDir, dataDir, stateDir, cacheDir, runtimeDir, iconsDir] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }

    public static func expandTilde(_ path: String) -> String {
        guard !path.isEmpty else { return path }
        return (path as NSString).expandingTildeInPath
    }
}
