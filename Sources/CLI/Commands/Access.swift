import ArgumentParser
import Foundation
import LabCore

struct Console: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Open a node's serial console in a new Terminal window.",
        discussion: """
            Close the window to detach; the VM keeps running. Every key goes to the VM.
            \(Product.environmentPrefix)_TERMINAL names another terminal app to open, for example iTerm.
            """
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Node name.", completion: .nodes) var node: String

    @MainActor
    func run() async throws {
        let loaded = try global.loadLab()
        guard LabProcess.running(loaded.stateDirectory) != nil else {
            throw global.fail("lab '\(loaded.lab.name)' is not running. Start it with \(Product.name) up.")
        }
        // Fail here, not in the new window, when the node is not running or
        // its OS has no serial console (the console part says what to use).
        _ = try global.control(loaded, ControlRequest(op: "console-check", node: node))
        let app: String
        do {
            app = try ConsoleWindow.open(loaded: loaded, node: node)
        } catch {
            throw global.fail(String(describing: error))
        }
        if global.json {
            try Output.jsonObject(["ok": true, "node": node, "window": true, "app": app])
        } else {
            Term.success(
                "Opened the console of \(node.bold) in \(app)",
                detail: ["close the window to detach; the VM keeps running"]
            )
        }
    }
}

/// Internal: what the console window runs. Attaches this terminal to the
/// node's serial console until the window closes or the lab stops.
struct ConsoleAttach: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "__console",
        abstract: "Internal: serial console in this terminal (run by the console window).",
        shouldDisplay: false
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Node name.", completion: .nodes) var node: String

    @MainActor
    func run() async throws {
        let loaded = try global.loadLab()
        do {
            try await ConsoleSession(loaded: loaded, node: node).run()
        } catch let error as ExitCode {
            throw error
        } catch {
            throw global.fail(String(describing: error))
        }
    }
}

/// Opens a terminal window that runs `vz __console` for one node.
/// A .command file opened with `open -a` needs no Automation permission
/// (AppleScript `do script` would), and LaunchServices brings the window to
/// the front because the user started it.
enum ConsoleWindow {
    /// Terminal app to open, from $VZ_TERMINAL. Default: Terminal.
    static var app: String {
        let value =
            ProcessInfo.processInfo.environment[Product.environment("TERMINAL")]?.trimmingCharacters(in: .whitespaces)
            ?? ""
        return value.isEmpty ? "Terminal" : value
    }

    /// Returns the name of the app that was opened.
    @discardableResult
    static func open(loaded: LoadedLab, node: String) throws -> String {
        let directory = loaded.stateDirectory.node(node).root
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let script = directory.appendingPathComponent("console.command")
        let command = [
            DetachedProcess.executablePath(), "__console",
            "-f", loaded.file.path,
            "--state", loaded.stateDirectory.root.path,
            node,
        ].map(shellQuote).joined(separator: " ")
        let text = """
            #!/bin/sh
            # Written by \(Product.name) node console: the serial console of node '\(node)'.
            clear
            exec \(command)

            """
        try text.write(to: script, atomically: true, encoding: .utf8)
        guard chmod(script.path, 0o755) == 0 else {
            throw CommandFailure(message: "cannot make \(script.path) executable: \(String(cString: strerror(errno)))")
        }

        let app = Self.app
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", app, script.path]
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let reason = message.trimmingCharacters(in: .whitespacesAndNewlines)
            throw CommandFailure(
                message: "could not open a \(app) window: \(reason)"
            )
        }
        return app
    }

    /// Single-quotes a word for /bin/sh.
    static func shellQuote(_ word: String) -> String {
        "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

struct Display: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Open a node's graphics window (needs displays).")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Node name.", completion: .nodes) var node: String

    func run() async throws {
        let loaded = try global.loadLab()
        let result = try global.control(loaded, ControlRequest(op: "display", node: node))
        if global.json {
            try Output.json(result)
        } else {
            Term.success("Opened the display of \(node.bold)")
        }
    }
}
