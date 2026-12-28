import Foundation
import Testing
@testable import IconKeepCore

@Suite("UserDefaultsZeroCallAuditTests", .serialized)
struct UserDefaultsZeroCallAuditTests {
    private static let auditedSourceDirectories = [
        "Sources/IconKeepCore",
        "Sources/IconKeepUI",
        "Sources/IconKeepCLI",
        "Sources/IconKeepApp"
    ]

    @Test func sourcesHaveZeroUserDefaultsReferences() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        for relativeDirectory in Self.auditedSourceDirectories {
            let directory = repoRoot.appendingPathComponent(relativeDirectory, isDirectory: true)
            guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else {
                Issue.record("Missing \(relativeDirectory)")
                continue
            }
            var count = 0
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                count += 1
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                #expect(!content.contains("UserDefaults"), "\(fileURL.path) must not touch UserDefaults")
                #expect(!content.contains("@AppStorage"), "\(fileURL.path) must not use @AppStorage")
            }
            #expect(count > 0, "\(relativeDirectory) must contain Swift files")
        }
    }
}
