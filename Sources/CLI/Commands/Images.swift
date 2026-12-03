// Images.swift
//
// `vz image ls` and `vz image pull`: cloud disks, installer ISOs and
// macOS restore images from the image makers. Which file to fetch, how to
// prepare it and what to put in a lab file all come from the maker; this
// file only prints.

import ArgumentParser
import Foundation
import LabCore
import LabImages
import LabOS
import Synchronization

extension ImageKind: ExpressibleByArgument {}

struct ImageCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "image",
        abstract: "Download OS cloud disks, installer ISOs and macOS restore images for lab files.",
        subcommands: [ImageList.self, ImagePull.self]
    )

    /// `-o`: the images directory.
    static func directory(_ output: String?) -> URL {
        guard let output else { return DataHome.images }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let expanded = (output as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, relativeTo: cwd).standardizedFileURL
    }
}

struct ImageList: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ls",
        abstract: "List the images \(Product.name) can pull (disk, iso, ipsw), and the ones already pulled."
    )
    @Argument(help: "disk, iso or ipsw. Default: all.") var kind: ImageKind?
    @Option(name: [.short, .long], help: "Images directory. Default: ~/\(Product.dataDirectory)/images.")
    var output: String?
    @Flag(help: "Machine-readable JSON output.") var json = false

    func run() async throws {
        let directory = ImageCommand.directory(output)
        let fetcher = Composition.fetcher(images: directory)
        let entries = Composition.images.images(kind).map { maker in
            let path = fetcher.imagesDirectory.appendingPathComponent(maker.fileName)
            return ImageEntry(
                name: maker.reference.name,
                kind: maker.reference.kind.rawValue,
                title: maker.title,
                notes: maker.notes,
                support: maker.support.label,
                source: maker.source?.absoluteString,
                path: FileManager.default.fileExists(atPath: path.path) ? path.path : nil,
                aliases: maker.aliases
            )
        }
        if json {
            try Output.json(entries)
            return
        }
        // One section per kind; columns line up across all of them.
        let kinds = ImageKind.allCases.filter { kind in entries.contains { $0.kind == kind.rawValue } }
        let rows = entries.map { entry in
            [
                entry.path == nil ? Glyph.hollow.dim : Glyph.dot.green,
                entry.path == nil ? entry.name : entry.name.bold,
                entry.aliases.joined(separator: ", ").cyan,
                entry.title,
                (entry.source.flatMap(URL.init(string:))?.host() ?? "").dim,
                entry.notes.dim,
                entry.support == "experimental" ? "experimental".yellow : "",
            ]
        }
        let lines = Term.grid(rows, indent: Term.indent + "  ")
        for kind in kinds {
            Term.section(kind.rawValue + "  " + Self.heading(kind).dim)
            let shown = entries.indices.filter { entries[$0].kind == kind.rawValue }.map { lines[$0] }
            Screen.print(shown.joined(separator: "\n"))
        }
        let pulled = entries.filter { $0.path != nil }.count
        Term.summary(["\(pulled) of \(entries.count) pulled", "in \(DataHome.tildePath(directory))"])
        Term.next(["\(Product.name) image pull <name>"])
    }

    static func heading(_ kind: ImageKind) -> String {
        switch kind {
        case .disk: "cloud disks, ready to boot"
        case .iso: "installer ISOs"
        case .ipsw: "macOS restore images"
        }
    }
}

/// `vz image pull [disk|iso|ipsw] <name>`. Without a type it pulls the disk.
struct ImagePull: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pull",
        abstract: "Download a cloud disk, an installer ISO or a macOS restore image and verify it.",
        discussion: """
            \(Product.name) image pull debian-13        the cloud disk (same as pull disk debian-13)
            \(Product.name) image pull iso debian-13    the installer ISO
            \(Product.name) image pull ipsw macos       the newest macOS restore image this Mac can run

            The file is checked against the checksum list the distribution publishes,
            then prepared the way its image maker says (tar.xz, qcow2 and xz disks become
            raw disks; ISOs are kept as they are). The download stays in ~/\(Product.dataDirectory)/cache
            so the next pull of the same release is not fetched again.
            See \(Product.name) image ls for the names.
            """,
        subcommands: [ImagePullDisk.self, ImagePullISO.self, ImagePullIPSW.self],
        defaultSubcommand: ImagePullDisk.self
    )

    /// Options shared by `pull disk` and `pull iso`.
    struct Options: ParsableArguments {
        @Argument(help: "Image name or alias, for example debian-13 or ubuntu.", completion: .images) var name: String
        @Option(name: [.short, .long], help: "Images directory. Default: ~/\(Product.dataDirectory)/images.")
        var output: String?
        @Flag(help: "Pull again even if the image is already there.") var force = false
        @Flag(help: "Machine-readable JSON output.") var json = false
    }

    static func pull(_ kind: ImageKind, _ options: Options) async throws {
        let json = options.json
        let reference = ImageReference(kind, options.name.lowercased())
        guard let maker = Composition.images.image(reference) else {
            let known = Composition.images.images(kind).map(\.reference.name)
            var next: [String] = []
            for other in ImageKind.allCases where other != kind {
                if Composition.images.image(ImageReference(other, reference.name)) != nil {
                    next.append("\(Product.name) image pull \(other.rawValue) \(options.name)")
                }
            }
            next.append("\(Product.name) image ls")
            if json { throw Term.failure("no \(kind.label) named '\(options.name)'", json: true) }
            Term.error(
                "no \(kind.label) named '\(options.name)'",
                detail: ["known: " + known.joined(separator: ", ")],
                next: next
            )
            throw ExitCode.failure
        }
        let name = maker.reference.name
        let fetcher = Composition.fetcher(images: ImageCommand.directory(options.output))
        let destination = fetcher.imagesDirectory.appendingPathComponent(maker.fileName)
        let exists = FileManager.default.fileExists(atPath: destination.path)
        let command = "\(Product.name) image pull \(kind.rawValue) \(name)"

        if exists && !options.force {
            if json {
                try Output.jsonObject([
                    "ok": true, "name": name, "kind": kind.rawValue, "path": destination.path, "pulled": false,
                ])
            } else {
                Term.info("\(name.bold) is already pulled", detail: [DataHome.tildePath(destination)])
                labFile(maker.labFileLines(path: DataHome.tildePath(destination)))
                Term.next(["\(command) --force"])
            }
            return
        }

        if case .experimental(let why) = maker.support, !json {
            Term.warning("\(maker.title) is experimental", detail: [why])
        }
        if !json {
            // Who publishes the file, before anything is downloaded.
            let from = maker.source?.host().map { "from " + $0.bold } ?? ""
            Term.header(maker.title, [kind.label, from])
        }
        let steps = PullSteps(LiveSteps(enabled: !json))
        if !json { Term.gap() }
        let path: URL
        do {
            path = try await steps.live.whileRunning {
                try await maker.fetch(with: fetcher) { steps.show($0) }
            }
            steps.live.finishRunning(.done)
            steps.live.end()
        } catch {
            steps.live.finishRunning(.failed)
            steps.live.end()
            throw Term.failure(String(describing: error), json: json)
        }

        if json {
            try Output.jsonObject(["ok": true, "name": name, "kind": kind.rawValue, "path": path.path, "pulled": true])
            return
        }
        if exists && kind == .disk {
            Term.warning(
                "Replaced \(DataHome.tildePath(path))",
                detail: [
                    "Overlays made from the old file no longer match it: run \(Product.name) node reset for nodes that use it."
                ]
            )
        }
        Term.success("\(name.bold) is ready", detail: [DataHome.tildePath(path)])
        labFile(maker.labFileLines(path: DataHome.tildePath(path)))
    }

    /// What to put in the lab file: YAML in cyan, sentences dim.
    static func labFile(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        let shown = lines.map { line in
            line.range(of: #"^[a-z][A-Za-z0-9]*: "#, options: .regularExpression) != nil ? line.cyan : line.dim
        }
        Term.gap()
        Screen.print(Term.labeled("lab.yaml", shown))
    }
}

struct ImagePullDisk: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "disk",
        abstract: "Pull a cloud disk and write it as a raw disk."
    )
    @OptionGroup var options: ImagePull.Options

    func run() async throws { try await ImagePull.pull(.disk, options) }
}

struct ImagePullIPSW: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ipsw",
        abstract: "Pull a macOS restore image (IPSW), about 26 GB."
    )
    @OptionGroup var options: ImagePull.Options

    func run() async throws { try await ImagePull.pull(.ipsw, options) }
}

struct ImagePullISO: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "iso",
        abstract: "Pull an installer ISO."
    )
    @OptionGroup var options: ImagePull.Options

    func run() async throws { try await ImagePull.pull(.iso, options) }
}

struct ImageEntry: Encodable {
    let name: String
    /// "disk", "iso" or "ipsw".
    let kind: String
    let title: String
    let notes: String
    /// "tested" or "experimental".
    let support: String
    /// Where the image is published (the folder of its checksum list); nil for the macOS restore image.
    let source: String?
    /// Absolute path when the image has been pulled.
    let path: String?
    let aliases: [String]
}

/// Turns image fetcher events into steps: checksums, download, verify, unpack.
/// A new step ends the one before it.
private final class PullSteps: Sendable {
    let live: LiveSteps
    private struct Rate {
        var step = ""
        var started = ContinuousClock.now
        var checksums = ""
        var file = ""
    }
    private let rate = Mutex(Rate())

    init(_ live: LiveSteps) {
        self.live = live
    }

    func show(_ event: ImageFetcher.Event) {
        switch event {
        case .preparing(let message):
            begin("prepare", detail: message)
        case .fetchingChecksums(let list):
            rate.withLock { $0.checksums = list }
            begin("checksums", detail: list)
        case .source(let url):
            // The exact file and who serves it: the distribution, not vz.
            begin("source")
            live.finish("source", detail: Term.url(url), time: false)
        case .reusingDownload:
            begin("download")
            live.finish("download", detail: "already in ~/\(Product.dataDirectory)/cache".dim, time: false)
        case .downloading(let file, let received, let total):
            rate.withLock { $0.file = file }
            begin("download", detail: file)
            progress("download", UInt64(max(received, 0)), total.map { UInt64(max($0, 0)) })
        case .verifying(let digest):
            let list = rate.withLock { $0.checksums }
            let against = list.isEmpty ? "" : " against " + list
            begin("verify", detail: digest.rawValue.uppercased() + against.dim)
        case .unpacking(let verb, let done, let total):
            begin("unpack", detail: Self.unpacking(verb, file: rate.withLock { $0.file }))
            progress("unpack", done, total)
        }
    }

    private func begin(_ id: String, detail: String? = nil) {
        let fresh = rate.withLock { rate in
            guard rate.step != id else { return false }
            let previous = rate.step
            rate = Rate(step: id, started: .now, checksums: rate.checksums, file: rate.file)
            if !previous.isEmpty { live.finish(previous) }
            return true
        }
        if fresh || detail != nil { live.start(id, id, detail: detail) }
    }

    /// "tar.xz to raw disk": what the step turns into what. Copies keep the fetcher's word.
    static func unpacking(_ verb: String, file: String) -> String {
        guard verb != "Copying" else { return "copying" }
        let formats = ["tar.xz", "tar.gz", "qcow2.xz", "qcow2", "img.xz", "raw.xz", "xz"]
        guard let format = formats.first(where: { file.hasSuffix("." + $0) }) else { return verb.lowercased() }
        return "\(format) to raw disk"
    }

    private func progress(_ id: String, _ done: UInt64, _ total: UInt64?) {
        let started = rate.withLock { $0.started }
        let seconds = Output.seconds(ContinuousClock.now - started)
        let speed = seconds > 0.5 ? Double(done) / seconds : 0
        var parts: [String] = []
        if let total, total > 0 {
            parts.append("\(Int(Double(done) / Double(total) * 100))%".bold)
            parts.append(Bytes.pair(done, total))
            if speed > 0 {
                parts.append("\(Bytes.text(UInt64(speed)))/s".dim)
                parts.append(Bytes.remaining(Double(total - min(done, total)) / speed).dim)
            }
            live.update(id, fraction: Double(done) / Double(total), progress: parts.joined(separator: "  "))
        } else {
            parts.append(Bytes.text(done))
            if speed > 0 { parts.append("\(Bytes.text(UInt64(speed)))/s".dim) }
            live.update(id, progress: parts.joined(separator: "  "))
        }
    }
}
