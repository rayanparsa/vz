// DetachedProcess.swift
//
// Starts the lab process in its own session so closing the terminal does not
// stop the VMs. posix_spawn is used instead of fork, which is unsafe in Swift.

import Darwin
import Foundation

enum DetachedProcess {
    static func executablePath() -> String {
        if let path = Bundle.main.executablePath, FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        let argument = CommandLine.arguments[0]
        if argument.hasPrefix("/") { return argument }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        return URL(fileURLWithPath: argument, relativeTo: cwd).path
    }

    static func spawn(executable: String, arguments: [String], cwd: String, log: String) throws -> Int32 {
        var attributes: posix_spawnattr_t?
        guard posix_spawnattr_init(&attributes) == 0 else {
            throw CommandFailure(message: "could not start the lab process")
        }
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID))

        var actions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else {
            throw CommandFailure(message: "could not start the lab process")
        }
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, log, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, log, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        posix_spawn_file_actions_addchdir(&actions, cwd)

        let argv = [executable] + arguments
        var cArgs: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
        defer { for pointer in cArgs { free(pointer) } }
        var pid: pid_t = 0
        let result = posix_spawn(&pid, executable, &actions, &attributes, &cArgs, environ)
        guard result == 0 else {
            throw CommandFailure(message: "could not start the lab process: \(String(cString: strerror(result)))")
        }
        return pid
    }
}

/// SIGINT and SIGTERM in the lab process. A second signal powers off.
final class SignalTrap: @unchecked Sendable {
    private var sources: [DispatchSourceSignal] = []
    private var stopping = false
    private let fire: @Sendable (Bool) -> Void

    init(_ fire: @escaping @Sendable (Bool) -> Void) {
        self.fire = fire
    }

    func install() {
        for number in [SIGINT, SIGTERM] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                guard let self else { return }
                let force = self.stopping
                self.stopping = true
                self.fire(force)
            }
            source.resume()
            sources.append(source)
        }
    }
}
