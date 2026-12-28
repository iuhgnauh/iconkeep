import Foundation

public struct IconBackupEntry: Codable, Sendable, Equatable {
    public let appPath: String
    public let iconFileName: String

    public init(appPath: String, iconFileName: String) {
        self.appPath = appPath
        self.iconFileName = iconFileName
    }
}

public struct IconBackupManifest: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let exportedAt: Date
    public let entries: [IconBackupEntry]

    public init(
        schemaVersion: Int = IconBackupManifest.currentSchemaVersion,
        exportedAt: Date = Date(),
        entries: [IconBackupEntry]
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.entries = entries
    }
}

public struct IconBackupExportSummary: Codable, Sendable, Equatable {
    public let destinationPath: String
    public let exportedCount: Int
    public let skippedMissingSource: [String]

    public init(destinationPath: String, exportedCount: Int, skippedMissingSource: [String]) {
        self.destinationPath = destinationPath
        self.exportedCount = exportedCount
        self.skippedMissingSource = skippedMissingSource
    }
}

public struct IconBackupImportSummary: Codable, Sendable, Equatable {
    public let appliedPaths: [String]
    public let missingAppPaths: [String]
    public let missingAssetPaths: [String]
    public let failedPaths: [String]

    public init(
        appliedPaths: [String] = [],
        missingAppPaths: [String] = [],
        missingAssetPaths: [String] = [],
        failedPaths: [String] = []
    ) {
        self.appliedPaths = appliedPaths
        self.missingAppPaths = missingAppPaths
        self.missingAssetPaths = missingAssetPaths
        self.failedPaths = failedPaths
    }
}

public enum IconBackupError: Error, LocalizedError, Equatable {
    case manifestNotFound(String)
    case invalidManifest(String)

    public var errorDescription: String? {
        switch self {
        case .manifestNotFound(let path):
            return "Backup manifest not found at \(path)"
        case .invalidManifest(let detail):
            return "Invalid backup manifest: \(detail)"
        }
    }
}

/// Portable directory-based backup/restore for managed custom icons (`manifest.json` + `icons/`).
public enum IconBackupArchive {
    public static let manifestFileName = "manifest.json"
    public static let iconsFolderName = "icons"

    public static func exportBackup(
        to destinationDirectory: URL,
        ledger: StateLedger,
        paths: XDGPaths
    ) throws -> IconBackupExportSummary {
        let fm = FileManager.default
        let iconsOutDir = destinationDirectory.appendingPathComponent(iconsFolderName, isDirectory: true)
        try fm.createDirectory(at: iconsOutDir, withIntermediateDirectories: true)

        var entries: [IconBackupEntry] = []
        var skippedMissingSource: [String] = []
        var usedNames = Set<String>()

        for record in ledger.systemMutations.modifiedAppIcons {
            guard let sourcePath = AppIconManager.resolveIconSourcePath(
                forAppAt: record.appPath,
                recordedSourcePath: record.iconSourcePath,
                in: paths.iconsDir
            ) else {
                skippedMissingSource.append(record.appPath)
                continue
            }
            let srcURL = URL(fileURLWithPath: sourcePath)
            let ext = srcURL.pathExtension.isEmpty ? "png" : srcURL.pathExtension.lowercased()
            let base = AppIconManager.sanitizedArchiveBaseName(forAppAt: record.appPath)
            var fileName = "\(base).\(ext)"
            var suffix = 2
            while !usedNames.insert(fileName).inserted {
                fileName = "\(base)-\(suffix).\(ext)"
                suffix += 1
            }

            let dstURL = iconsOutDir.appendingPathComponent(fileName, isDirectory: false)
            if fm.fileExists(atPath: dstURL.path) {
                try fm.removeItem(at: dstURL)
            }
            try fm.copyItem(at: srcURL, to: dstURL)
            entries.append(IconBackupEntry(appPath: record.appPath, iconFileName: fileName))
        }

        let manifest = IconBackupManifest(entries: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        let manifestURL = destinationDirectory.appendingPathComponent(manifestFileName, isDirectory: false)
        try data.write(to: manifestURL, options: .atomic)

        return IconBackupExportSummary(
            destinationPath: destinationDirectory.standardizedFileURL.path,
            exportedCount: entries.count,
            skippedMissingSource: skippedMissingSource
        )
    }

    public static func loadManifest(from sourceDirectory: URL) throws -> IconBackupManifest {
        let manifestURL = sourceDirectory.appendingPathComponent(manifestFileName, isDirectory: false)
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw IconBackupError.manifestNotFound(manifestURL.path)
        }
        do {
            let data = try Data(contentsOf: manifestURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(IconBackupManifest.self, from: data)
        } catch {
            throw IconBackupError.invalidManifest(error.localizedDescription)
        }
    }

    public static func resolvedAssetURL(for entry: IconBackupEntry, in sourceDirectory: URL) -> URL? {
        let iconsDir = sourceDirectory.appendingPathComponent(iconsFolderName, isDirectory: true).standardizedFileURL
        let cleanName = URL(fileURLWithPath: entry.iconFileName).lastPathComponent
        guard !cleanName.isEmpty, cleanName == entry.iconFileName else { return nil }
        let candidate = iconsDir.appendingPathComponent(cleanName, isDirectory: false).standardizedFileURL
        let prefix = iconsDir.path.hasSuffix("/") ? iconsDir.path : iconsDir.path + "/"
        guard candidate.path.hasPrefix(prefix),
              FileManager.default.fileExists(atPath: candidate.path) else {
            return nil
        }
        return candidate
    }
}
