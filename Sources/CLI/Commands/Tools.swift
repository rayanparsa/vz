import ArgumentParser
import Foundation
import LabCore
import LabRuntime

struct Schema: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Print the lab file JSON Schema.")

    func run() async throws {
        do {
            print(try BundledFiles.schemaText())
        } catch {
            throw Term.failure(String(describing: error))
        }
    }
}

struct Version: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Print the \(Product.name) version.")
    func run() async throws { print(Product.fullVersion) }
}

/// Internal: the background process started by `vz up`.
/// It owns the VMs, switches and links of one lab and serves the other
/// commands over a unix socket in the state directory.
struct RunLab: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "__run-lab",
        abstract: "Internal: background process for one lab.",
        shouldDisplay: false
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Nodes to start. Default: all.") var nodes: [String] = []

    @MainActor
    func run() async throws {
        signal(SIGHUP, SIG_IGN)
        // A client that goes away while the lab process writes to it (Ctrl-C
        // on a command, a closed console window, a dropped port forward) must
        // only end that connection. By default SIGPIPE ends the process, and
        // with it every VM of the lab.
        signal(SIGPIPE, SIG_IGN)
        let loaded = try global.loadValidLab()
        let runner = LabRunner(loaded: loaded, planner: Composition.planner())
        runner.log = { message in
            FileHandle.standardError.write(Data((message + "\n").utf8))
        }
        let pid = Int32(ProcessInfo.processInfo.processIdentifier)
        try LabProcess.writePID(pid, to: loaded.stateDirectory.pidFile)
        try LabRegistry.shared.register(
            LabRecord(
                name: loaded.lab.name,
                file: loaded.file.path,
                state: loaded.stateDirectory.root.path,
                pid: pid
            )
        )

        let server = ControlServer(runner: runner)
        let signals = SignalTrap { force in
            Task { @MainActor in
                await runner.stop(force: force)
                server.stop()
            }
        }
        signals.install()

        let code = await Self.runLab(runner: runner, server: server, nodes: nodes)
        // The record stays: `vz ls` lists the lab as stopped until vz destroy.
        LabProcess.removePID(at: loaded.stateDirectory.pidFile)
        try? FileManager.default.removeItem(at: loaded.stateDirectory.controlSocket)
        withExtendedLifetime(signals) {}
        if code != 0 {
            throw ExitCode(code)
        }
    }

    /// Starts the lab, serves the control socket until the lab stops.
    /// Returns the process exit code.
    @MainActor
    static func runLab(runner: LabRunner, server: ControlServer, nodes: [String]) async -> Int32 {
        do {
            try await runner.start(nodes: nodes)
        } catch {
            fputs("error: \(runtimeMessage(error))\n", stderr)
            await runner.stop(force: true)
            return 1
        }
        guard runner.isRunning else {
            fputs("error: every node stopped during startup\n", stderr)
            return 1
        }
        do {
            try server.start()
        } catch {
            fputs("error: \(runtimeMessage(error))\n", stderr)
            await runner.stop(force: true)
            return 1
        }
        await server.serve()
        await runner.waitUntilStopped()
        return 0
    }
}
