// Housekeeping.swift
//
// Commands for every lab at once, not for one lab file:
//   vz shutdown   stop every running lab on this Mac
//   vz clean      report, or delete, what vz keeps in ~/.vz
//
// Running labs come from the registry in ~/.vz/labs, which knows every
// running lab, including labs whose `state:` directory is elsewhere.

import ArgumentParser
import Foundation
import LabCore

/// Options of the commands that act on every lab: no lab file, so no -f or --state.
struct MachineWideOptions: ParsableArguments {
    @Flag(help: "Machine-readable JSON output.")
    var json = false

    func fail(_ message: String) -> Error {
        Term.failure(message, json: json)
    }

    func confirm(_ prompt: String, yes: Bool) throws {
        if yes { return }
        guard isatty(STDIN_FILENO) == 1 else { throw fail("pass --yes to confirm") }
        guard Term.ask(prompt) else { throw fail("aborted, nothing changed") }
    }
}

struct Shutdown: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Stop every running lab on this Mac.",
        discussion: "Each lab shuts its nodes down (ACPI), like \(Product.name) down. --force powers them off."
    )
    @OptionGroup var global: MachineWideOptions
    @Flag(help: "Power off without waiting for the guests.") var force = false
    @Option(help: "Seconds each lab waits for a graceful shutdown.") var timeout: Int = 60

    func run() async throws {
        let labs = LabRegistry.shared.running()
        if labs.isEmpty {
            if global.json {
                try Output.json([ShutdownResult]())
            } else {
                Term.info("No running labs")
            }
            return
        }
        let steps = LiveSteps(enabled: !global.json)
        if !global.json {
            Term.header(
                "Stopping \(Output.plural(labs.count, "lab"))",
                [force ? "power off" : "ACPI, up to \(timeout)s each"]
            )
            Term.gap()
        }
        for lab in labs { steps.add(lab.state, lab.name, detail: Term.displayPath(lab.file ?? lab.state).dim) }
        var results: [ShutdownResult] = []
        for lab in labs {
            steps.start(lab.state)
            let force = force
            let timeout = timeout
            let result =
                (try? await steps.whileRunning { await Self.stop(lab, force: force, timeout: timeout) })
                ?? ShutdownResult(name: lab.name, file: lab.file ?? lab.state, stopped: false, result: "unknown")
            if result.stopped {
                steps.finish(lab.state, detail: "stopped".green)
            } else {
                steps.finish(lab.state, .failed, detail: result.result.red)
            }
            results.append(result)
        }
        steps.end()
        if global.json {
            try Output.json(results)
        }
        if results.contains(where: { !$0.stopped }) {
            if !global.json { Term.next(["\(Product.name) shutdown --force"]) }
            throw ExitCode.failure
        }
    }

    /// Asks one lab process to stop everything and waits for it to exit.
    static func stop(_ lab: LabEntry, force: Bool, timeout: Int) async -> ShutdownResult {
        let state = StateDirectory(root: URL(fileURLWithPath: lab.state))
        let request = ControlRequest(op: "down", force: force, timeout: timeout)
        var problem: String?
        do {
            let response = try ControlChannel.call(socket: state.controlSocket.path, request: request)
            if !response.ok { problem = response.error ?? "the lab refused to stop" }
        } catch {
            // The lab process can close the socket as it exits: fine if it is gone.
            problem = String(describing: error)
        }
        if await Down.waitForExit(state) {
            return ShutdownResult(name: lab.name, file: lab.file ?? lab.state, stopped: true, result: "stopped")
        }
        return ShutdownResult(
            name: lab.name,
            file: lab.file ?? lab.state,
            stopped: false,
            result: "still running (pid \(lab.pid ?? 0))" + (problem.map { ": \($0)" } ?? "")
        )
    }
}

struct ShutdownResult: Encodable {
    let name: String
    let file: String
    let stopped: Bool
    let result: String
}

struct Clean: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show, or delete, what \(Product.name) keeps in ~/\(Product.dataDirectory).",
        discussion: """
            Without a flag, only shows what is there and how much disk it takes.
              --cache    downloads kept so the next image pull is fast (always safe)
              --state    ~/\(Product.dataDirectory)/state of labs that are not running: their disk overlays,
                         UEFI and Mac state and logs; they start fresh next time
              --images   pulled base images; refused while any lab runs
              --all      all three
            Running labs are never touched. A lab whose state: directory is outside
            ~/\(Product.dataDirectory) keeps it; remove that one with \(Product.name) destroy in its folder.
            """
    )
    @OptionGroup var global: MachineWideOptions
    @Flag(help: "Delete the download cache.") var cache = false
    @Flag(help: "Delete the state of labs that are not running.") var state = false
    @Flag(help: "Delete pulled images (only when no lab runs).") var images = false
    @Flag(help: "Delete the cache, stopped labs' state and images.") var all = false
    @Flag(help: "Do not ask for confirmation.") var yes = false

    func run() async throws {
        let running = LabRegistry.shared.running()
        let runningStates = Set(running.map { URL(fileURLWithPath: $0.state).standardizedFileURL.path })
        let stateItems = Self.items(in: DataHome.state)
        let report: [Target] = [
            Target(name: "cache", folder: DataHome.cache, items: Self.items(in: DataHome.cache)),
            Target(
                name: "state",
                folder: DataHome.state,
                items: stateItems.filter { !runningStates.contains($0.standardizedFileURL.path) },
                kept: stateItems.filter { runningStates.contains($0.standardizedFileURL.path) }
            ),
            Target(name: "images", folder: DataHome.images, items: Self.items(in: DataHome.images)),
        ]

        let chosen = Set(
            report.map(\.name).filter { name in
                all || (name == "cache" && cache) || (name == "state" && state) || (name == "images" && images)
            }
        )
        guard !chosen.isEmpty else {
            try show(report, running: running.count)
            return
        }
        if chosen.contains("images") && !running.isEmpty {
            throw global.fail(
                "\(Output.plural(running.count, "lab")) running; their nodes read the base images. "
                    + "Stop them first (\(Product.name) shutdown), or leave out --images"
            )
        }

        let doomed = report.filter { chosen.contains($0.name) }.flatMap(\.items)
        guard !doomed.isEmpty else {
            if global.json {
                try Output.jsonObject(["ok": true, "removed": [String]()])
            } else {
                Term.info("Nothing to delete")
            }
            return
        }
        let total = doomed.reduce(0) { $0 + Self.size(of: $1) }
        try global.confirm(
            "Delete \(Output.plural(doomed.count, "item")) (\(Self.gigabytes(total))) from \(DataHome.tildePath(DataHome.root))?",
            yes: yes
        )
        var removed: [String] = []
        for url in doomed {
            do {
                try FileManager.default.removeItem(at: url)
                removed.append(url.path)
            } catch {
                Term.warning("Could not delete \(DataHome.tildePath(url))", detail: [error.localizedDescription])
            }
        }
        if global.json {
            try Output.jsonObject(["ok": removed.count == doomed.count, "removed": removed])
        } else {
            var detail = [
                "deleted \(Output.plural(removed.count, "item")) from " + chosen.sorted().joined(separator: ", ")
            ]
            if let kept = report.first(where: { $0.name == "state" })?.kept, chosen.contains("state"), !kept.isEmpty {
                detail.append("kept the state of \(Output.plural(kept.count, "running lab"))")
            }
            Term.success("Freed \(Self.gigabytes(total).bold)", detail: detail)
        }
    }

    struct Target {
        let name: String
        let folder: URL
        let items: [URL]
        var kept: [URL] = []
    }

    /// What `vz clean` would delete, without deleting anything.
    func show(_ report: [Target], running: Int) throws {
        if global.json {
            try Output.json(
                report.map { target in
                    CleanReport(
                        name: target.name,
                        folder: target.folder.path,
                        items: target.items.count,
                        bytes: target.items.reduce(0) { $0 + Self.size(of: $1) },
                        keptRunning: target.kept.count
                    )
                }
            )
            return
        }
        Term.header("Disk use", [DataHome.tildePath(DataHome.root)])
        Term.gap()
        var rows = [["", "folder", "items", "size", "delete with"].map(\.dim)]
        var sum: Int64 = 0
        for target in report {
            let size = target.items.reduce(0) { $0 + Self.size(of: $1) }
            sum += size
            var items = "\(target.items.count)"
            if !target.kept.isEmpty { items += " +\(target.kept.count) running".dim }
            rows.append([
                target.name.bold, DataHome.tildePath(target.folder).dim, items, Self.gigabytes(size),
                "--\(target.name)".cyan,
            ])
        }
        rows.append(["total".dim, "", "", Self.gigabytes(sum).bold, "--all".cyan])
        Term.printGrid(rows, align: [.left, .left, .right, .right, .left])
        Term.summary(
            ["nothing deleted"] + (running > 0 ? ["\(Output.plural(running, "running lab")) never touched"] : [])
        )
        Term.next(["\(Product.name) clean --cache", "\(Product.name) clean --all"])
    }

    /// The entries of a folder, without hidden files.
    static func items(in folder: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted().map { folder.appendingPathComponent($0) }
    }

    /// Bytes on disk: sparse disks count only what is allocated.
    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        if let values = try? url.resourceValues(forKeys: keys), values.isDirectory != true {
            return Int64(values.totalFileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        if let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) {
            for case let file as URL in walker {
                total += Int64((try? file.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }

    static func gigabytes(_ bytes: Int64) -> String {
        bytes >= 1_000_000_000
            ? String(format: "%.1f GB", Double(bytes) / 1e9) : String(format: "%.0f MB", Double(bytes) / 1e6)
    }
}

struct CleanReport: Encodable {
    let name: String
    let folder: String
    let items: Int
    let bytes: Int64
    let keptRunning: Int
}
