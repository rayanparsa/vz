import ArgumentParser
import Foundation
import LabCore
import LabRuntime

struct Init: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Create a starter lab.yaml in this folder, or copy a bundled example lab.",
        discussion: """
            \(Product.name) init                          a one-node starter lab.yaml
            \(Product.name) init --example 14             the whole example folder: lab.yaml, README.md, init/, ...
            \(Product.name) init --example ospf-triangle  the same, by name
            """
    )
    @OptionGroup var global: GlobalOptions
    @Option(
        help: "Copy a bundled example lab: its number or name, for example 14 or ospf-triangle.",
        completion: .examples
    )
    var example: String?

    func run() async throws {
        let destination = URL(fileURLWithPath: global.file)
        if FileManager.default.fileExists(atPath: destination.path) {
            throw global.fail("\(global.file) already exists")
        }
        guard let example else {
            do {
                try Self.starter.write(to: destination, atomically: true, encoding: .utf8)
            } catch {
                throw global.fail("cannot write \(global.file): \(error.localizedDescription)")
            }
            if global.json {
                try Output.jsonObject(["ok": true, "file": destination.path])
            } else {
                Term.success(
                    "Created \(global.file.bold)",
                    detail: ["one node, vm1, on a NAT switch with a Debian 13 cloud disk"],
                    next: ["\(Product.name) image pull debian-13", "\(Product.name) up"]
                )
            }
            return
        }
        let written: [String]
        do {
            written = try Self.copy(example: try BundledFiles.example(named: example), to: destination)
        } catch {
            throw global.fail(String(describing: error))
        }
        if global.json {
            try Output.jsonObject(["ok": true, "file": destination.path, "files": written])
        } else {
            Term.success("Copied example \(example.bold) " + Output.plural(written.count, "file").dim)
            Term.printGrid(
                written.enumerated().map { index, name in
                    [Term.branch(index, of: written.count), name.dim]
                },
                indent: Term.indent + "  "
            )
            Term.next(["README.md lists the images to pull and what to try".dim, "\(Product.name) up"])
        }
    }

    /// Copies every file of the example folder next to `destination`; its lab.yaml becomes
    /// `destination`. Refuses before writing anything if a file is already there.
    static func copy(example folder: URL, to destination: URL) throws -> [String] {
        let fm = FileManager.default
        let target = destination.deletingLastPathComponent()
        guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else {
            throw CommandFailure(message: "cannot read \(folder.path)")
        }
        var files: [(from: URL, to: URL, name: String)] = []
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true else { continue }
            let relative = String(url.standardizedFileURL.path.dropFirst(folder.standardizedFileURL.path.count + 1))
            let to = relative == "lab.yaml" ? destination : target.appendingPathComponent(relative)
            files.append((url, to, relative == "lab.yaml" ? destination.lastPathComponent : relative))
        }
        let existing = files.filter { fm.fileExists(atPath: $0.to.path) }.map(\.name)
        guard existing.isEmpty else {
            throw CommandFailure(message: "already here: \(existing.joined(separator: ", ")). Use an empty folder.")
        }
        for file in files.sorted(by: { $0.name < $1.name }) {
            try fm.createDirectory(at: file.to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: file.from, to: file.to)
        }
        return files.map(\.name).sorted()
    }

    static let starter = """
        # yaml-language-server: $schema=\(Product.schemaURL)
        schemaVersion: \(Lab.supportedSchemaVersion)
        name: lab

        # Needs: \(Product.name) image pull disk debian-13
        nodes:
          - name: vm1
            cpus: 2
            memory: 2GiB
            disks:
              - { path: ~/\(Product.dataDirectory)/images/debian-13-genericcloud-arm64.raw, overlay: true }
            interfaces:
              - { name: eth0, attach: switch/lan }

        switches:
          lan:
            nat4: true
            ipv4Subnet: 10.30.0.0/24

        """
}

struct Validate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Check the lab file: schema and semantic rules.")
    @OptionGroup var global: GlobalOptions

    func run() async throws {
        let loaded = try global.loadLab()
        let lab = loaded.lab
        let issues = Composition.validate(loaded)

        if global.json {
            try Output.json(ValidationReport(file: global.file, lab: lab.name, issues: issues))
        } else {
            Output.issues(issues, file: global.file)
            if issues.hasErrors {
                Term.error("\(global.file) has \(Output.issueCount(issues))")
            } else {
                var summary = [
                    Output.plural(lab.nodes.count, "node"),
                    Output.plural(lab.switches.count, "switch"),
                    Output.plural(lab.links.count, "link"),
                ]
                if !lab.storages.isEmpty {
                    summary.append(Output.plural(lab.storages.count, "storage"))
                }
                var title = "\(lab.name.bold) is valid"
                if !issues.warnings.isEmpty { title += ", with \(Output.issueCount(issues))" }
                Term.success(
                    title,
                    detail: [summary.joined(separator: "  \(Glyph.separator)  ")],
                    next: ["\(Product.name) up"]
                )
            }
        }
        if issues.hasErrors {
            throw ExitCode.failure
        }
    }
}

struct Up: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Create switches, links and disks, then start nodes.",
        discussion:
            "Starts a background process and returns. Attach with \(Product.name) node console. Stop with \(Product.name) down."
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Nodes to start. Default: all.", completion: .nodes) var nodes: [String] = []

    func run() async throws {
        // Timed from the command, so the number is what the user waited for.
        let started = ContinuousClock.now
        let loaded = try global.loadValidLab()
        let unknown = nodes.filter { loaded.lab.node(named: $0) == nil }
        if !unknown.isEmpty {
            throw global.fail("unknown node: \(unknown.joined(separator: ", "))")
        }
        if let pid = LabProcess.running(loaded.stateDirectory) {
            throw global.fail(
                "lab '\(loaded.lab.name)' is already running (pid \(pid)). Stop it with \(Product.name) down."
            )
        }
        LabProcess.removePID(at: loaded.stateDirectory.pidFile)
        try? FileManager.default.removeItem(at: loaded.stateDirectory.controlSocket)
        try FileManager.default.createDirectory(at: loaded.stateDirectory.root, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: loaded.stateDirectory.logFile.path, contents: Data())

        var arguments = ["__run-lab", "-f", loaded.file.path, "--state", loaded.stateDirectory.root.path]
        for _ in 0..<global.verbose { arguments.append("-v") }
        if !nodes.isEmpty {
            arguments.append("--")
            arguments.append(contentsOf: nodes)
        }
        if !global.json { Term.header(loaded.lab.name, [Term.displayPath(loaded.file.path, limit: 60)]) }
        let steps = LiveSteps(enabled: !global.json)
        Term.gap()
        steps.start("process", "lab process", detail: "starting")
        let pid: Int32
        do {
            pid = try DetachedProcess.spawn(
                executable: DetachedProcess.executablePath(),
                arguments: arguments,
                cwd: loaded.directory.path,
                log: loaded.stateDirectory.logFile.path
            )
        } catch {
            steps.finishRunning(.failed)
            steps.end()
            throw global.fail(String(describing: error))
        }
        // `up` starts every node it names (all of them by default): each gets its timer now.
        for node in loaded.lab.nodes where nodes.isEmpty || nodes.contains(node.name) {
            steps.start("node:" + node.name, node.name, detail: "starting".dim)
        }
        let log = Term.displayPath(loaded.stateDirectory.logFile.path, limit: 70)
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline {
            if Self.hasExited(pid) {
                steps.finishRunning(.failed)
                steps.end()
                throw global.fail("the lab failed to start", detail: Self.tail(loaded.stateDirectory.logFile, log))
            }
            let request = ControlRequest(op: "ping")
            if let response = try? ControlChannel.call(
                socket: loaded.stateDirectory.controlSocket.path,
                request: request
            ),
                response.ok
            {
                steps.finish("process", detail: "pid \(pid)".dim)
                let nodes = response.result?.nodes ?? []
                for node in nodes { Self.show(node, in: steps) }
                // A node installing its OS (macOS) counts as started: the install continues in the
                // lab process and `vz node ls` shows its progress.
                let ready = !nodes.isEmpty && nodes.allSatisfy { Self.isUp($0.state) }
                if ready {
                    steps.end()
                    try report(
                        response.result ?? ControlResult(name: loaded.lab.name),
                        pid: pid,
                        elapsed: ContinuousClock.now - started
                    )
                    return
                }
                if nodes.contains(where: Self.hasFailed) {
                    kill(pid, SIGTERM)
                    steps.finishRunning(.failed)
                    steps.end()
                    throw global.fail(
                        "a node stopped during startup",
                        detail: Self.tail(loaded.stateDirectory.logFile, log)
                    )
                }
            }
            steps.tick()
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        steps.finishRunning(.failed)
        steps.end()
        throw global.fail("timed out waiting for the lab to start", detail: ["log: \(log)"])
    }

    static func isUp(_ state: String) -> Bool {
        state == "running" || state == "paused" || state.hasPrefix("installing")
    }

    static func hasFailed(_ node: NodeReport) -> Bool {
        node.state == "stopped" || node.state == "error" || node.state == "install failed"
            || node.state == "first start failed"
    }

    /// One step per node: a spinner while it starts, ✓ with its state and first address once up.
    static func show(_ node: NodeReport, in steps: LiveSteps) {
        let id = "node:" + node.name
        guard !steps.isFinished(id) else { return }
        let state = Term.state(node.state)
        let address = node.interfaces.compactMap(\.ip).first ?? ""
        let detail = [state.word, address].filter { !$0.isEmpty }.joined(separator: "  ")
        if isUp(node.state) {
            steps.start(id, node.name)
            steps.finish(id, detail: detail)
        } else if hasFailed(node) {
            steps.start(id, node.name)
            steps.finish(id, .failed, detail: detail)
        } else {
            steps.start(id, node.name, detail: detail)
        }
    }

    /// True once the child has exited. kill(pid, 0) is not enough: an exited
    /// child stays a zombie until its parent reaps it, so it looks alive.
    static func hasExited(_ pid: Int32) -> Bool {
        var status: Int32 = 0
        let result = waitpid(pid, &status, WNOHANG)
        return result == pid || (result == -1 && errno == ECHILD)
    }

    func report(_ result: ControlResult, pid: Int32, elapsed: Duration) throws {
        if global.json {
            var enriched = result
            enriched.pid = pid
            enriched.ready = true
            enriched.seconds = Output.seconds(elapsed)
            try Output.json(enriched)
            return
        }
        var next = ["\(Product.name) node ls", "\(Product.name) down"]
        if let first = result.nodeNames?.first ?? result.nodes?.first?.name {
            let console = result.nodes?.first { $0.name == first }?.console ?? true
            next.insert("\(Product.name) node \(console ? "console" : "display") \(first)", at: 0)
        }
        let count = Output.plural((result.nodes ?? []).count, "node")
        Term.gap()
        Term.line("\(Glyph.dot.green) \("running".green.bold)  \(count) up in \(Output.duration(elapsed))")
        Term.next(next)
    }

    /// The end of the lab log, dim, for a failed start.
    static func tail(_ url: URL, _ shown: String) -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return ["no log at \(shown)"] }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).suffix(20).map(String.init)
        guard !lines.isEmpty else { return ["the log is empty: \(shown)"] }
        return ["last lines of \(shown):", ""] + lines.map { "│ " + $0 }
    }
}

struct Down: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Shut down every node (ACPI) and end the lab process. --force powers off."
    )
    @OptionGroup var global: GlobalOptions
    @Flag(help: "Power off without waiting for the guests.") var force = false
    @Option(help: "Seconds to wait for a graceful shutdown.") var timeout: Int = 60

    func run() async throws {
        try await Self.stop(global, nodes: [], force: force, timeout: timeout)
    }
}

struct Stop: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Shut down nodes (ACPI). --force powers off. The lab keeps running."
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Nodes to stop.", completion: .nodes) var nodes: [String]
    @Flag(help: "Power off without waiting for the guests.") var force = false
    @Option(help: "Seconds to wait for a graceful shutdown.") var timeout: Int = 60

    func run() async throws {
        try await Down.stop(global, nodes: nodes, force: force, timeout: timeout)
    }
}

extension Down {
    /// Stops the given nodes, or the whole lab when `nodes` is empty.
    static func stop(_ global: GlobalOptions, nodes: [String], force: Bool, timeout: Int) async throws {
        let started = ContinuousClock.now
        let loaded = try global.loadLab()
        guard LabProcess.running(loaded.stateDirectory) != nil else {
            throw global.fail("lab '\(loaded.lab.name)' is not running")
        }
        let what = nodes.isEmpty ? loaded.lab.name : nodes.joined(separator: ", ")
        let how = force ? "powering off" : "shutting down (ACPI, up to \(timeout)s)"
        let steps = LiveSteps(enabled: !global.json)
        if !global.json { Term.gap() }
        steps.start("stop", what, detail: how.dim)
        var result: ControlResult
        do {
            result = try await steps.whileRunning {
                do {
                    let reply = try LabClient.call(
                        loaded,
                        ControlRequest(op: "down", nodes: nodes, force: force, timeout: timeout)
                    )
                    // The whole lab is down once its lab process has exited, not at the reply.
                    if nodes.isEmpty { _ = await waitForExit(loaded.stateDirectory) }
                    return reply
                } catch {
                    // Stopping the whole lab ends the lab process, which can close the
                    // socket before its reply arrives. That is success if it is gone.
                    guard nodes.isEmpty, await waitForExit(loaded.stateDirectory) else { throw error }
                    return ControlResult(name: loaded.lab.name)
                }
            }
        } catch {
            steps.finish("stop", .failed)
            steps.end()
            throw global.fail(String(describing: error))
        }
        steps.finish("stop", detail: (force ? "powered off" : "stopped").green)
        steps.end()
        let elapsed = ContinuousClock.now - started
        if global.json {
            result.seconds = Output.seconds(elapsed)
            try Output.json(result)
        } else if nodes.isEmpty {
            Term.next(["\(Product.name) up"])
        } else {
            // A stopped node starts again with node restart; up refuses while the lab runs.
            Term.next(["\(Product.name) node restart \(nodes.joined(separator: " "))", "\(Product.name) node ls"])
        }
    }

    /// Waits up to 10 seconds for the lab process to exit.
    static func waitForExit(_ state: StateDirectory) async -> Bool {
        for _ in 0..<200 {
            if LabProcess.running(state) == nil { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }
}

struct Restart: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Stop and start nodes.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Nodes to restart.", completion: .nodes) var nodes: [String]

    func run() async throws {
        let loaded = try global.loadLab()
        if global.json {
            try Output.json(try global.control(loaded, ControlRequest(op: "restart", nodes: nodes)))
            return
        }
        let steps = LiveSteps()
        Term.gap()
        steps.start("restart", nodes.joined(separator: ", "), detail: "restarting".dim)
        do {
            _ = try await steps.whileRunning { try LabClient.call(loaded, ControlRequest(op: "restart", nodes: nodes)) }
        } catch {
            steps.finish("restart", .failed)
            steps.end()
            throw global.fail(String(describing: error))
        }
        steps.finish("restart", detail: "restarted".green)
        try await Self.warnAboutDroppedReservations(global, loaded, nodes: nodes, steps: steps)
        steps.end()
    }

    /// macOS can drop a switch's DHCP reservations from /etc/bootptab a few seconds
    /// after a VM's network interface restarts, when another NAT lab runs.
    /// Says so now, instead of letting the guest quietly take a pool address.
    static func warnAboutDroppedReservations(
        _ global: GlobalOptions,
        _ loaded: LoadedLab,
        nodes: [String],
        steps: LiveSteps
    ) async throws {
        let reserved = loaded.lab.nodes.filter { nodes.contains($0.name) }.contains { node in
            node.interfaces.contains { interface in
                guard case .switch(let name) = interface.attach else { return false }
                return !(loaded.lab.switches[name]?.dhcpReservations.isEmpty ?? true)
            }
        }
        guard reserved else { return }
        steps.start("dhcp", "dhcp", detail: "checking the address reservations".dim)
        try await steps.whileRunning { try await Task.sleep(for: .seconds(4)) }
        guard let status = try? LabClient.call(loaded, ControlRequest(op: "status", nodes: nodes)) else {
            steps.finish("dhcp", .warning, detail: "could not ask the lab process")
            return
        }
        let dropped = (status.nodes ?? []).flatMap { node in
            node.interfaces.filter { $0.reservedIP != nil && $0.reservationActive == false }
                .map { "\(node.name)/\($0.name) \($0.reservedIP ?? "")" }
        }
        guard !dropped.isEmpty else {
            steps.finish("dhcp", detail: "reservations kept".green)
            return
        }
        steps.finish("dhcp", .warning, detail: "reservation dropped: \(dropped.joined(separator: ", "))".yellow)
        steps.end()
        Term.warning(
            "macOS's DHCP server dropped the reservation of \(dropped.joined(separator: ", ")) after the restart.",
            detail: [
                "The guest will get a pool address. Run \(Product.name) down and \(Product.name) up to restore it."
            ]
        )
    }
}

struct Pause: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Freeze nodes in memory.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Nodes to pause.", completion: .nodes) var nodes: [String]

    func run() async throws {
        let loaded = try global.loadLab()
        let result = try global.control(loaded, ControlRequest(op: "pause", nodes: nodes))
        if global.json {
            try Output.json(result)
        } else {
            Term.success(
                "Paused \(nodes.joined(separator: ", ").bold)",
                next: ["\(Product.name) node resume \(nodes.joined(separator: " "))"]
            )
        }
    }
}

struct Resume: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Resume paused nodes.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Nodes to resume.", completion: .nodes) var nodes: [String]

    func run() async throws {
        let loaded = try global.loadLab()
        let result = try global.control(loaded, ControlRequest(op: "resume", nodes: nodes))
        if global.json {
            try Output.json(result)
        } else {
            Term.success("Resumed \(nodes.joined(separator: ", ").bold)")
        }
    }
}

struct Reset: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Discard disk overlays, the seed and the platform's state of nodes (macOS installs again)."
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Nodes to reset.", completion: .nodes) var nodes: [String]
    @Flag(help: "Do not ask for confirmation.") var yes = false

    func run() async throws {
        let loaded = try global.loadValidLab()
        let unknown = nodes.filter { loaded.lab.node(named: $0) == nil }
        if !unknown.isEmpty {
            throw global.fail("unknown node: \(unknown.joined(separator: ", "))")
        }
        if LabProcess.running(loaded.stateDirectory) != nil {
            throw global.fail("lab '\(loaded.lab.name)' is running. Run \(Product.name) down before reset.")
        }
        try global.confirm(
            "Reset \(nodes.joined(separator: ", "))? This deletes their overlays and platform state.",
            yes: yes
        )
        var removed: [String] = []
        for name in nodes {
            let directory = loaded.stateDirectory.node(name)
            let platformFiles = loaded.lab.node(named: name).map(Composition.platforms.resetFileNames(for:)) ?? []
            for url in directory.resettableFiles(platformFiles: platformFiles) {
                try FileManager.default.removeItem(at: url)
                removed.append(url.path)
            }
        }
        if global.json {
            try Output.jsonObject(["ok": true, "removed": removed])
        } else if removed.isEmpty {
            Term.info("Nothing to reset: \(nodes.joined(separator: ", ")) already start fresh")
        } else {
            let names = removed.map { URL(fileURLWithPath: $0).lastPathComponent }
            Term.success(
                "Reset \(nodes.joined(separator: ", ").bold) " + "\(Output.plural(removed.count, "file")) deleted".dim
            )
            Term.printGrid(
                names.enumerated().map { index, name in
                    [Term.branch(index, of: names.count), name.dim]
                },
                indent: Term.indent + "  "
            )
            Term.next(["\(Product.name) up"])
        }
    }
}

struct Destroy: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Stop the lab and delete its state directory.")
    @OptionGroup var global: GlobalOptions
    @Flag(help: "Do not ask for confirmation.") var yes = false

    func run() async throws {
        let loaded = try global.loadLab()
        try global.confirm(
            "Delete lab '\(loaded.lab.name)' and its state in \(Term.displayPath(loaded.stateDirectory.root.path))?",
            yes: yes
        )
        if LabProcess.running(loaded.stateDirectory) != nil {
            _ = try? LabClient.call(loaded, ControlRequest(op: "down", force: true, timeout: 20))
            let deadline = Date().addingTimeInterval(30)
            while let pid = LabProcess.running(loaded.stateDirectory), Date() < deadline {
                if LabProcess.isAlive(pid) { try await Task.sleep(nanoseconds: 200_000_000) } else { break }
            }
            if let pid = LabProcess.running(loaded.stateDirectory) {
                kill(pid, SIGKILL)
                try await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        LabRegistry.shared.unregister(state: loaded.stateDirectory.root.path)
        if FileManager.default.fileExists(atPath: loaded.stateDirectory.root.path) {
            try FileManager.default.removeItem(at: loaded.stateDirectory.root)
        }
        if global.json {
            try Output.jsonObject(["ok": true, "removed": loaded.stateDirectory.root.path])
        } else {
            Term.success(
                "Destroyed \(loaded.lab.name.bold)",
                detail: ["deleted \(Term.displayPath(loaded.stateDirectory.root.path, limit: 70))"],
                next: ["\(Product.name) up"]
            )
        }
    }
}
