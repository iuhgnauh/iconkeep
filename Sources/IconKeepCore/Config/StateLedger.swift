import Foundation

public struct UIState: Codable, Sendable, Equatable {
    public var windowWidth: Double?
    public var windowHeight: Double?
    public var lastLoginSessionID: String?

    public init(
        windowWidth: Double? = nil,
        windowHeight: Double? = nil,
        lastLoginSessionID: String? = nil
    ) {
        self.windowWidth = windowWidth
        self.windowHeight = windowHeight
        self.lastLoginSessionID = lastLoginSessionID
    }
}

public struct ModifiedAppIconRecord: Codable, Sendable, Equatable {
    public var appPath: String
    public var iconSourcePath: String
    public var modifiedAt: Date
    public var bundleIconRelativePath: String?
    public var bundleIconBackupPath: String?
    public var bundleIconSHA256: String?
    public var neutralinoIconEntryPath: String?
    public var neutralinoIconBackupPath: String?
    public var neutralinoIconSHA256: String?

    public init(
        appPath: String,
        iconSourcePath: String,
        modifiedAt: Date = Date(),
        bundleIconRelativePath: String? = nil,
        bundleIconBackupPath: String? = nil,
        bundleIconSHA256: String? = nil,
        neutralinoIconEntryPath: String? = nil,
        neutralinoIconBackupPath: String? = nil,
        neutralinoIconSHA256: String? = nil
    ) {
        self.appPath = appPath
        self.iconSourcePath = iconSourcePath
        self.modifiedAt = modifiedAt
        self.bundleIconRelativePath = bundleIconRelativePath
        self.bundleIconBackupPath = bundleIconBackupPath
        self.bundleIconSHA256 = bundleIconSHA256
        self.neutralinoIconEntryPath = neutralinoIconEntryPath
        self.neutralinoIconBackupPath = neutralinoIconBackupPath
        self.neutralinoIconSHA256 = neutralinoIconSHA256
    }

    private enum CodingKeys: String, CodingKey {
        case appPath
        case iconSourcePath
        case modifiedAt
        case bundleIconRelativePath
        case bundleIconBackupPath
        case bundleIconSHA256
        case neutralinoIconEntryPath
        case neutralinoIconBackupPath
        case neutralinoIconSHA256
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.appPath = try c.decode(String.self, forKey: .appPath)
        self.iconSourcePath = try c.decode(String.self, forKey: .iconSourcePath)
        self.modifiedAt = try c.decode(Date.self, forKey: .modifiedAt)
        self.bundleIconRelativePath = try c.decodeIfPresent(String.self, forKey: .bundleIconRelativePath)
        self.bundleIconBackupPath = try c.decodeIfPresent(String.self, forKey: .bundleIconBackupPath)
        self.bundleIconSHA256 = try c.decodeIfPresent(String.self, forKey: .bundleIconSHA256)
        self.neutralinoIconEntryPath = try c.decodeIfPresent(String.self, forKey: .neutralinoIconEntryPath)
        self.neutralinoIconBackupPath = try c.decodeIfPresent(String.self, forKey: .neutralinoIconBackupPath)
        self.neutralinoIconSHA256 = try c.decodeIfPresent(String.self, forKey: .neutralinoIconSHA256)
    }
}

public struct SystemMutationsLedger: Codable, Sendable, Equatable {
    public var loginItemInstalled: Bool
    public var modifiedAppIcons: [ModifiedAppIconRecord]
    public var installedCliPath: String?

    public init(
        loginItemInstalled: Bool = false,
        modifiedAppIcons: [ModifiedAppIconRecord] = [],
        installedCliPath: String? = nil
    ) {
        self.loginItemInstalled = loginItemInstalled
        self.modifiedAppIcons = modifiedAppIcons
        self.installedCliPath = installedCliPath
    }

    private enum CodingKeys: String, CodingKey {
        case loginItemInstalled
        case modifiedAppIcons
        case installedCliPath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.loginItemInstalled = try c.decodeIfPresent(Bool.self, forKey: .loginItemInstalled) ?? false
        self.modifiedAppIcons = try c.decodeIfPresent([ModifiedAppIconRecord].self, forKey: .modifiedAppIcons) ?? []
        self.installedCliPath = try c.decodeIfPresent(String.self, forKey: .installedCliPath)
    }
}

public struct StateLedger: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var ui: UIState
    public var systemMutations: SystemMutationsLedger

    public init(
        schemaVersion: Int = 1,
        ui: UIState = UIState(),
        systemMutations: SystemMutationsLedger = SystemMutationsLedger()
    ) {
        self.schemaVersion = schemaVersion
        self.ui = ui
        self.systemMutations = systemMutations
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case ui
        case systemMutations
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.ui = try c.decodeIfPresent(UIState.self, forKey: .ui) ?? UIState()
        self.systemMutations = try c.decodeIfPresent(SystemMutationsLedger.self, forKey: .systemMutations) ?? SystemMutationsLedger()
    }

    public static func load(from url: URL = XDGPaths.shared.stateFile) -> StateLedger {
        PersistenceStore.loadJSON(
            StateLedger.self,
            from: url,
            dateDecodingStrategy: .iso8601,
            defaultValue: { StateLedger() }
        )
    }

    public func save(to url: URL = XDGPaths.shared.stateFile) throws {
        try PersistenceStore.saveJSON(self, to: url, dateEncodingStrategy: .iso8601)
    }

    @discardableResult
    public static func mutate(
        at url: URL = XDGPaths.shared.stateFile,
        _ transform: (inout StateLedger) throws -> Void
    ) throws -> StateLedger {
        try PersistenceStore.mutate(
            StateLedger.self,
            at: url,
            dateStrategy: (.iso8601, .iso8601),
            defaultValue: { StateLedger() },
            transform: transform
        )
    }
}
