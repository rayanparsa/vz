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
                path: FileManager.default.fileExists(atPath: path.path) ? path.path : nil,
                aliases: maker.aliases
            )
        }
        if json {
            try Output.json(entries)
            return
        }
        Term.table(
            ["Name", "Type", "Alias", "Release", "Notes", "Support", "Pulled"],
            entries.map { entry in
                [
                    entry.name, entry.kind, entry.aliases.joined(separator: ", "), entry.title, entry.notes,
                    entry.support, entry.path == nil ? "-" : "yes",
                ]
            }
        )
        Term.line("Images directory: \(DataHome.tildePath(directory))")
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
        @Argument(help: "Image name or alias, for example debian-13 or ubuntu.") var name: String
        @Option(name: [.short, .long], help: "Images directory. Default: ~/\(Product.dataDirectory)/images.")
        var output: String?
        @Flag(help: "Pull again even if the image is already there.") var force = false
        @Flag(help: "Machine-readable JSON output.") var json = false
    }

    static func pull(_ kind: ImageKind, _ options: Options) async throws {
        let json = options.json
        let reference = ImageReference(kind, options.name.lowercased())
        guard let maker = Composition.images.image(reference) else {
            var message = "no \(kind.label) named '\(options.name)'"
            message += ". Known \(kind.label)s: " + Composition.images.images(kind).map(\.reference.name).joined(separator: ", ")
            for other in ImageKind.allCases where other != kind {
                if Composition.images.image(ImageReference(other, reference.name)) != nil {
                    message += "\nFor the \(other.label): \(Product.name) image pull \(other.rawValue) \(options.name)"
                }
            }
            throw Term.failure(message, json: json)
        }
        let name = maker.reference.name
        let fetcher = Composition.fetcher(images: ImageCommand.directory(options.output))
        let destination = fetcher.imagesDirectory.appendingPathComponent(maker.fileName)
        let exists = FileManager.default.fileExists(atPath: destination.path)
        let command = "\(Product.name) image pull \(kind.rawValue) \(name)"

        if exists && !options.force {
            if json {
                try Output.jsonObject(["ok": true, "name": name, "kind": kind.rawValue, "path": destination.path, "pulled": false])
            } else {
                Term.info(
                    "The \(name) \(kind.label) is already at \(DataHome.tildePath(destination))",
                    takeaways: maker.labFileLines(path: DataHome.tildePath(destination)) + ["\(command) --force to fetch it again"]
                )
            }
            return
        }

        if case .experimental(let why) = maker.support, !json {
            Term.warning("\(maker.title) is experimental.", takeaway: why)
        }
        let progress = Progress(enabled: !json && isatty(STDERR_FILENO) == 1)
        if !json { Term.info("Pulling \(maker.title) (\(kind.label))") }
        let path: URL
        do {
            path = try await maker.fetch(with: fetcher) { progress.show($0) }
            progress.end()
        } catch {
            progress.end()
            throw Term.failure(String(describing: error), json: json)
        }

        if json {
            try Output.jsonObject(["ok": true, "name": name, "kind": kind.rawValue, "path": path.path, "pulled": true])
            return
        }
        if exists && kind == .disk {
            Term.warning(
                "Replaced \(DataHome.tildePath(path)).",
                takeaway: "Overlays made from the old file no longer match it: run \(Product.name) node reset for nodes that use it."
            )
        }
        Term.success("Wrote \(DataHome.tildePath(path))", next: maker.labFileLines(path: DataHome.tildePath(path)))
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
    /// Absolute path when the image has been pulled.
    let path: String?
    let aliases: [String]
}

/// One progress line on stderr, redrawn in place. Silent when stderr is not a terminal.
private final class Progress: Sendable {
    private struct State {
        var lastDraw = ContinuousClock.now - .seconds(1)
        var drawn = false
        var phase = ""
    }

    private let enabled: Bool
    private let state = Mutex(State())

    init(enabled: Bool) {
        self.enabled = enabled
    }

    func show(_ event: ImageFetcher.Event) {
        guard enabled else { return }
        let phase: String
        let line: String
        switch event {
        case .preparing(let message):
            phase = message
            line = message
        case .fetchingChecksums(let list):
            phase = "checksums"
            line = "Checking \(list)"
        case .reusingDownload:
            phase = "reuse"
            line = "Using the download in ~/\(Product.dataDirectory)/cache"
        case .downloading(let file, let received, let total):
            phase = "download"
            line = "Downloading \(file)  \(Self.amount(UInt64(received), total.map(UInt64.init)))"
        case .verifying(let digest):
            phase = "verify"
            line = "Verifying \(digest.rawValue.uppercased())"
        case .unpacking(let verb, let done, let total):
            phase = "unpack"
            line = "\(verb)  \(Self.amount(done, total))"
        }
        state.withLock { state in
            let now = ContinuousClock.now
            let newPhase = phase != state.phase
            guard newPhase || now - state.lastDraw >= .milliseconds(150) else { return }
            if newPhase && state.drawn { FileHandle.standardError.write(Data("\n".utf8)) }
            FileHandle.standardError.write(Data("\r\u{1B}[2K\(line)".utf8))
            state.lastDraw = now
            state.drawn = true
            state.phase = phase
        }
    }

    func end() {
        guard enabled else { return }
        state.withLock { state in
            if state.drawn { FileHandle.standardError.write(Data("\n".utf8)) }
            state.drawn = false
        }
    }

    static func amount(_ done: UInt64, _ total: UInt64?) -> String {
        guard let total, total > 0 else { return megabytes(done) }
        let percent = Int(Double(done) / Double(total) * 100)
        return "\(percent)%  \(megabytes(done)) / \(megabytes(total))"
    }

    static func megabytes(_ bytes: UInt64) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_000_000)
    }
}
