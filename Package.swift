// swift-tools-version: 6.0
import Foundation
import PackageDescription

let developerFrameworksSearchPaths: [String] = {
    var candidates = [
        "/Library/Developer/CommandLineTools/Library/Developer/Frameworks",
        "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks"
    ]
    if let envDir = ProcessInfo.processInfo.environment["DEVELOPER_DIR"] {
        candidates.insert("\(envDir)/Platforms/MacOSX.platform/Developer/Library/Frameworks", at: 0)
        candidates.insert("\(envDir)/Developer/Frameworks", at: 1)
    }
    return candidates.filter { path in
        FileManager.default.fileExists(atPath: "\(path)/Testing.framework")
    }
}()

let testingSearchFlags: [String] = developerFrameworksSearchPaths.flatMap { ["-F", $0] }

let releaseSwiftSettings: [SwiftSetting] = [
    .unsafeFlags(["-Osize"], .when(configuration: .release))
]

let releaseLinkerSettings: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "-dead_strip", "-Xlinker", "-no_exported_symbols"], .when(configuration: .release))
]

let testSwiftSettings: [SwiftSetting] = testingSearchFlags.isEmpty ? [] : [
    .unsafeFlags(testingSearchFlags)
]

let testLinkerSettings: [LinkerSetting] = {
    guard !developerFrameworksSearchPaths.isEmpty else { return [] }
    var flags = testingSearchFlags + ["-framework", "Testing"]
    for fwPath in developerFrameworksSearchPaths {
        flags += ["-Xlinker", "-rpath", "-Xlinker", fwPath]
        let usrLib = URL(fileURLWithPath: fwPath)
            .deletingLastPathComponent()
            .appendingPathComponent("usr/lib")
            .path
        if FileManager.default.fileExists(atPath: usrLib) {
            flags += ["-Xlinker", "-rpath", "-Xlinker", usrLib]
        }
    }
    return [.unsafeFlags(flags)]
}()

let package = Package(
    name: "IconKeep",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "IconKeepApp", targets: ["IconKeepApp"]),
        .executable(name: "iconkeep", targets: ["IconKeepCLI"]),
        .executable(name: "IconKeepTestRunner", targets: ["IconKeepTestRunner"])
    ],
    targets: [
        .target(
            name: "IconKeepCore",
            path: "Sources/IconKeepCore",
            swiftSettings: releaseSwiftSettings
        ),
        .executableTarget(
            name: "IconKeepCLI",
            dependencies: ["IconKeepCore"],
            path: "Sources/IconKeepCLI",
            swiftSettings: releaseSwiftSettings,
            linkerSettings: releaseLinkerSettings
        ),
        .target(
            name: "IconKeepUI",
            dependencies: ["IconKeepCore"],
            path: "Sources/IconKeepUI",
            resources: [
                .process("Resources")
            ],
            swiftSettings: releaseSwiftSettings
        ),
        .executableTarget(
            name: "IconKeepApp",
            dependencies: ["IconKeepUI", "IconKeepCore"],
            path: "Sources/IconKeepApp",
            swiftSettings: releaseSwiftSettings,
            linkerSettings: releaseLinkerSettings
        ),
        .target(
            name: "IconKeepCoreTests",
            dependencies: ["IconKeepCore"],
            path: "Tests/IconKeepCoreTests",
            swiftSettings: testSwiftSettings
        ),
        .target(
            name: "IntegrationTests",
            dependencies: ["IconKeepCore", "IconKeepUI"],
            path: "Tests/IntegrationTests",
            swiftSettings: testSwiftSettings
        ),
        .executableTarget(
            name: "IconKeepTestRunner",
            dependencies: ["IconKeepCoreTests", "IntegrationTests", "IconKeepCore", "IconKeepUI"],
            path: "Tests/IconKeepTestRunner",
            swiftSettings: testSwiftSettings,
            linkerSettings: testLinkerSettings
        )
    ]
)
