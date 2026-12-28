import Foundation
import IconKeepCore

@main
struct IconKeepCLI {
    static let version = AppIdentity.version

    struct ParsedGlobalOptions: Equatable {
        var jsonOutput = false
        var offlineOnly = false
        var nonInteractive = false
        var socketOverride: String?
        var commandArgs: [String] = []
    }

    static func main() async {
        let rawArgs = Array(CommandLine.arguments.dropFirst())
        let jsonRequestedEarly = rawArgs.contains("--json")
        let global: ParsedGlobalOptions
        do {
            global = try extractGlobalOptions(from: rawArgs)
        } catch {
            emitError(error, json: jsonRequestedEarly)
            Foundation.exit(1)
        }

        guard let first = global.commandArgs.first else {
            print(CLIHelp.usage())
            return
        }
        if first == "--help" || first == "-h" {
            print(CLIHelp.usage())
            return
        }
        if first == "help" {
            let topic = global.commandArgs.dropFirst().first
            print(CLIHelp.usage(for: topic))
            return
        }
        if first == "--version" || first == "-v" || first == "version" {
            if global.jsonOutput {
                CLIFormatters.printJSON(AnyCodable(["name": AnyCodable(AppIdentity.cliName), "version": AnyCodable(version)]))
            } else {
                print("\(AppIdentity.cliName) \(version)")
            }
            return
        }

        let restArgs = Array(global.commandArgs.dropFirst())
        if restArgs.contains("--help") || restArgs.contains("-h") {
            print(CLIHelp.usage(for: first))
            return
        }

        let paths = XDGPaths.shared
        let socketURL = global.socketOverride.map { URL(fileURLWithPath: $0) } ?? paths.rpcSocketURL

        do {
            try await handleCommand(
                args: global.commandArgs,
                jsonOutput: global.jsonOutput,
                offlineOnly: global.offlineOnly,
                nonInteractive: global.nonInteractive,
                socketURL: socketURL,
                paths: paths
            )
        } catch {
            emitError(error, json: global.jsonOutput)
            Foundation.exit(1)
        }
    }

    private static func emitError(_ error: Error, json: Bool) {
        if json {
            let code: AnyCodable
            let message: String
            if let rpcErr = error as? RPCError {
                code = AnyCodable(rpcErr.code)
                message = rpcErr.message
            } else if error is ParseIssue {
                code = AnyCodable(RPCErrorCode.invalidParams)
                message = error.localizedDescription
            } else {
                code = AnyCodable(RPCErrorCode.internalError)
                message = error.localizedDescription
            }
            let payload = AnyCodable([
                "error": AnyCodable([
                    "code": code,
                    "message": AnyCodable(message)
                ])
            ])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(payload),
               let str = String(data: data, encoding: .utf8) {
                fputs(str + "\n", stderr)
                return
            }
        }
        fputs("Error: \(error.localizedDescription)\n", stderr)
    }

    static func extractGlobalOptions(from rawArgs: [String]) throws -> ParsedGlobalOptions {
        let valueFlags: Set<String> = [
            "--app", "--appearance", "--language",
            "--auto-heal", "--deep-compat"
        ]
        var result = ParsedGlobalOptions()
        var idx = 0
        while idx < rawArgs.count {
            let arg = rawArgs[idx]
            if arg == "--json" {
                result.jsonOutput = true
                idx += 1
                continue
            }
            if arg == "--offline" {
                result.offlineOnly = true
                idx += 1
                continue
            }
            if arg == "--non-interactive" {
                result.nonInteractive = true
                idx += 1
                continue
            }
            if arg == "--socket" {
                guard idx + 1 < rawArgs.count else {
                    throw ParseIssue.invalid("Missing value for --socket")
                }
                result.socketOverride = rawArgs[idx + 1]
                idx += 2
                continue
            }
            if valueFlags.contains(arg), idx + 1 < rawArgs.count {
                result.commandArgs.append(arg)
                result.commandArgs.append(rawArgs[idx + 1])
                idx += 2
                continue
            }
            result.commandArgs.append(arg)
            idx += 1
        }
        return result
    }

    private static func handleCommand(
        args: [String],
        jsonOutput: Bool,
        offlineOnly: Bool,
        nonInteractive: Bool,
        socketURL: URL,
        paths: XDGPaths
    ) async throws {
        guard let command = args.first else { return }
        let rest = Array(args.dropFirst())
        var (method, params, requiresLiveApp) = try parseRPCInvocation(command: command, args: rest)

        if nonInteractive {
            params["allowElevation"] = AnyCodable(false)
        }

        if offlineOnly, requiresLiveApp {
            throw ParseIssue.invalid("This command requires the running \(AppIdentity.appName) app and cannot run with --offline")
        }

        let response: RPCResponse
        if offlineOnly {
            let dispatcher = CommandDispatcher(paths: paths)
            response = await dispatcher.dispatch(RPCRequest(method: method, params: params))
        } else {
            let client = RPCClient(socketURL: socketURL)
            do {
                response = try client.send(method: method, params: params, timeout: 15)
            } catch let error as RPCClientError where error.serviceUnavailable {
                if requiresLiveApp {
                    guard try await ensureAppRunning(socketURL: socketURL, foreground: method == "ui.open") else {
                        throw error
                    }
                    response = try client.send(method: method, params: params, timeout: 15)
                } else {
                    let dispatcher = CommandDispatcher(paths: paths)
                    response = await dispatcher.dispatch(RPCRequest(method: method, params: params))
                }
            }
        }

        if let err = response.error {
            throw err
        }
        guard let result = response.result else { return }

        if jsonOutput {
            CLIFormatters.printJSON(result)
        } else {
            CLIFormatters.printHuman(method: method, result: result)
        }

        if method == "reset",
           let failures = result.dictionaryValue?["failures"]?.arrayValue,
           !failures.isEmpty {
            fflush(stdout)
            Foundation.exit(1)
        }
    }

    private static func ensureAppRunning(socketURL: URL, foreground: Bool) async throws -> Bool {
        guard let appURL = locateAppBundle() else { return false }
        let args = foreground ? [appURL.path] : ["-g", appURL.path]
        let status = ProcessTable.runSync(executable: "/usr/bin/open", arguments: args).exitStatus
        guard status == 0 else { return false }

        let client = RPCClient(socketURL: socketURL)
        for _ in 0..<40 {
            if client.isServerReachable() { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return client.isServerReachable()
    }

    private static func locateAppBundle() -> URL? {
        let fm = FileManager.default
        let exeURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let maybeContents = exeURL.deletingLastPathComponent().deletingLastPathComponent()
        if maybeContents.lastPathComponent == "Contents" {
            let candidate = maybeContents.deletingLastPathComponent()
            if candidate.pathExtension == "app", fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        let home = fm.homeDirectoryForCurrentUser
        let candidates = [
            URL(fileURLWithPath: "/Applications/\(AppIdentity.appName).app"),
            home.appendingPathComponent("Applications/\(AppIdentity.appName).app"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build/\(AppIdentity.appName).app")
        ]
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }

    private enum ParseIssue: LocalizedError {
        case invalid(String)
        var errorDescription: String? {
            switch self { case .invalid(let msg): return msg }
        }
    }

    static func parseRPCInvocation(
        command: String,
        args: [String]
    ) throws -> (method: String, params: [String: AnyCodable], requiresLiveApp: Bool) {
        switch command {
        case "status":
            return ("status", [:], false)
        case "ui":
            let settings = args.first == "settings"
            return ("ui.open", settings ? ["settings": AnyCodable(true)] : [:], true)
        case "quit":
            return ("app.quit", [:], true)
        case "list", "ls", "verify":
            return ("icon.verify", [:], false)
        case "heal":
            var params: [String: AnyCodable] = ["refresh": AnyCodable(args.contains("--refresh"))]
            if let app = optionValue("--app", in: args) {
                params["app"] = AnyCodable(app)
            }
            return ("icon.heal", params, false)
        case "set":
            guard args.count >= 2 else {
                throw ParseIssue.invalid("Usage: iconkeep set <app-path> <image-path>")
            }
            return ("icon.set", ["app": AnyCodable(args[0]), "image": AnyCodable(args[1])], false)
        case "restore":
            guard let app = args.first else {
                throw ParseIssue.invalid("Usage: iconkeep restore <app-path>")
            }
            return ("icon.restore", ["app": AnyCodable(app)], false)
        case "export":
            guard let dir = args.first else {
                throw ParseIssue.invalid("Usage: iconkeep export <backup-dir>")
            }
            return ("icon.export", ["dir": AnyCodable(dir)], false)
        case "import":
            guard let dir = args.first else {
                throw ParseIssue.invalid("Usage: iconkeep import <backup-dir>")
            }
            return ("icon.import", ["dir": AnyCodable(dir)], false)
        case "settings":
            var params: [String: AnyCodable] = [:]
            if let v = optionValue("--appearance", in: args) { params["appearance"] = AnyCodable(v) }
            if let v = optionValue("--language", in: args) { params["language"] = AnyCodable(v) }
            if let v = optionValue("--auto-heal", in: args) { params["autoHeal"] = AnyCodable(parseBool(v)) }
            if let v = optionValue("--deep-compat", in: args) { params["deepCompatibility"] = AnyCodable(parseBool(v)) }
            guard !params.isEmpty else {
                throw ParseIssue.invalid("Specify at least one settings flag")
            }
            return ("settings.set", params, false)
        case "reset":
            return (
                "reset",
                [
                    "removeXdg": AnyCodable(args.contains("--remove-xdg")),
                    "removeCli": AnyCodable(args.contains("--remove-cli"))
                ],
                false
            )
        default:
            throw ParseIssue.invalid("Unknown command '\(command)'. Run 'iconkeep --help' for usage.")
        }
    }

    private static func parseBool(_ raw: String) -> Bool {
        raw == "on" || raw == "true" || raw == "1"
    }

    private static func optionValue(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }
}
