import Darwin
import Foundation

public enum ProcessTable: Sendable {
    @discardableResult
    public static func runSync(
        executable: String,
        arguments: [String] = [],
        extraEnvironment: [String: String] = [:],
        captureOutput: Bool = false,
        mergeStderr: Bool = false,
        workingDirectory: String? = nil
    ) -> (exitStatus: Int32, output: Data) {
        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }

        posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        if let workingDirectory, !workingDirectory.isEmpty {
            posix_spawn_file_actions_addchdir_np(&fileActions, workingDirectory)
        }

        var pipeFds: [Int32] = [-1, -1]
        if captureOutput {
            guard pipe(&pipeFds) == 0 else {
                return (-1, Data())
            }
            posix_spawn_file_actions_addclose(&fileActions, pipeFds[0])
            posix_spawn_file_actions_adddup2(&fileActions, pipeFds[1], STDOUT_FILENO)
            if mergeStderr {
                posix_spawn_file_actions_adddup2(&fileActions, pipeFds[1], STDERR_FILENO)
            } else {
                posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
            }
            posix_spawn_file_actions_addclose(&fileActions, pipeFds[1])
        } else {
            posix_spawn_file_actions_addopen(&fileActions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
            posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        }

        let fullArgs = [executable] + arguments
        var cArgs: [UnsafeMutablePointer<CChar>?] = fullArgs.map { strdup($0) }
        cArgs.append(nil)
        defer { for ptr in cArgs where ptr != nil { free(ptr) } }

        var envMap = ProcessInfo.processInfo.environment
        for (k, v) in extraEnvironment {
            envMap[k] = v
        }
        let envStrings = envMap.map { "\($0.key)=\($0.value)" }
        var cEnv: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) }
        cEnv.append(nil)
        defer { for ptr in cEnv where ptr != nil { free(ptr) } }

        var pid: pid_t = 0
        let spawnRet = posix_spawn(&pid, executable, &fileActions, nil, cArgs, cEnv)
        if spawnRet != 0 {
            if captureOutput {
                close(pipeFds[0])
                close(pipeFds[1])
            }
            return (-1, Data())
        }

        var output = Data()
        if captureOutput {
            close(pipeFds[1])
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = read(pipeFds[0], &buffer, buffer.count)
                if n > 0 {
                    output.append(buffer, count: n)
                } else if n == -1 && errno == EINTR {
                    continue
                } else {
                    break
                }
            }
            close(pipeFds[0])
        }

        var statLoc: Int32 = 0
        while waitpid(pid, &statLoc, 0) == -1 && errno == EINTR {}

        let exitStatus: Int32
        if (statLoc & 0x7f) == 0 {
            exitStatus = (statLoc >> 8) & 0xff
        } else {
            exitStatus = 128 + (statLoc & 0x7f)
        }
        return (exitStatus, output)
    }
}
