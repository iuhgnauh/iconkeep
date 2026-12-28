import Foundation

public struct GeneralConfig: Codable, Sendable, Equatable {
    public var launchAtLogin: Bool
    public var hideDockIconWhenClosed: Bool
    public var appearance: String
    public var language: String
    public var autoSyncCliOnLaunch: Bool

    public init(
        launchAtLogin: Bool = false,
        hideDockIconWhenClosed: Bool = true,
        appearance: String = "system",
        language: String = "system",
        autoSyncCliOnLaunch: Bool = true
    ) {
        self.launchAtLogin = launchAtLogin
        self.hideDockIconWhenClosed = hideDockIconWhenClosed
        self.appearance = appearance
        self.language = language
        self.autoSyncCliOnLaunch = autoSyncCliOnLaunch
    }

    private enum CodingKeys: String, CodingKey {
        case launchAtLogin
        case hideDockIconWhenClosed
        case appearance
        case language
        case autoSyncCliOnLaunch
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        self.hideDockIconWhenClosed = try c.decodeIfPresent(Bool.self, forKey: .hideDockIconWhenClosed) ?? true
        self.appearance = try c.decodeIfPresent(String.self, forKey: .appearance) ?? "system"
        self.language = try c.decodeIfPresent(String.self, forKey: .language) ?? "system"
        self.autoSyncCliOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .autoSyncCliOnLaunch) ?? true
    }
}

public struct IconsConfig: Codable, Sendable, Equatable {
    public var autoHeal: Bool
    public var deepCompatibility: Bool

    public init(
        autoHeal: Bool = true,
        deepCompatibility: Bool = false
    ) {
        self.autoHeal = autoHeal
        self.deepCompatibility = deepCompatibility
    }

    private enum CodingKeys: String, CodingKey {
        case autoHeal
        case deepCompatibility
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.autoHeal = try c.decodeIfPresent(Bool.self, forKey: .autoHeal) ?? true
        self.deepCompatibility = try c.decodeIfPresent(Bool.self, forKey: .deepCompatibility) ?? false
    }
}

public struct AppConfig: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var general: GeneralConfig
    public var icons: IconsConfig

    public init(
        schemaVersion: Int = AppConfig.currentSchemaVersion,
        general: GeneralConfig = GeneralConfig(),
        icons: IconsConfig = IconsConfig()
    ) {
        self.schemaVersion = schemaVersion
        self.general = general
        self.icons = icons
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case general
        case icons
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.general = try c.decodeIfPresent(GeneralConfig.self, forKey: .general) ?? GeneralConfig()
        self.icons = try c.decodeIfPresent(IconsConfig.self, forKey: .icons) ?? IconsConfig()
    }

    public static func load(from url: URL = XDGPaths.shared.configFile) -> AppConfig {
        PersistenceStore.loadJSON(AppConfig.self, from: url, defaultValue: { AppConfig() })
    }

    public func save(to url: URL = XDGPaths.shared.configFile) throws {
        try PersistenceStore.saveJSON(self, to: url)
    }

    @discardableResult
    public static func mutate(
        at url: URL = XDGPaths.shared.configFile,
        _ transform: (inout AppConfig) throws -> Void
    ) throws -> AppConfig {
        try PersistenceStore.mutate(AppConfig.self, at: url, defaultValue: { AppConfig() }, transform: transform)
    }
}
