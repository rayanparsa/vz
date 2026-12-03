// LabClient.swift
//
// CLI side of the control socket.

import Foundation
import LabCore

enum LabClient {
    static func call(_ loaded: LoadedLab, _ request: ControlRequest) throws -> ControlResult {
        let path = loaded.stateDirectory.controlSocket.path
        let response: ControlResponse
        do {
            response = try ControlChannel.call(socket: path, request: request)
        } catch let error as ControlChannelError {
            throw CommandFailure(message: runningHint(loaded, error.description))
        }
        guard response.ok else {
            throw CommandFailure(message: response.error ?? "the lab process rejected the command")
        }
        return response.result ?? ControlResult()
    }

    static func runningHint(_ loaded: LoadedLab, _ message: String) -> String {
        if message == "lab is not running" {
            return "lab '\(loaded.lab.name)' is not running. Start it with \(Product.name) up."
        }
        return message
    }
}

enum BundledFiles {
    static func schemaText() throws -> String {
        for url in search(relative: "../share/\(Product.name)/schema/27.json") {
            if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        }
        if let url = resourceBundle?.url(forResource: "27", withExtension: "json") {
            return try String(contentsOf: url, encoding: .utf8)
        }
        throw CommandFailure(message: "the JSON Schema resource is missing. Rebuild with make build.")
    }

    /// The folder of a bundled example. `name` is its folder name ("22-node-features"),
    /// its number ("22") or the part after the number ("node-features").
    static func example(named name: String) throws -> URL {
        guard let root = examplesRoot() else {
            throw CommandFailure(message: "bundled examples are missing. Rebuild with make build.")
        }
        let folders = exampleFolders(in: root)
        let match = folders.first { folder in
            folder == name || folder.split(separator: "-", maxSplits: 1).first.map(String.init) == name
                || folder.split(separator: "-", maxSplits: 1).dropFirst().first.map(String.init) == name
        }
        if let match { return root.appendingPathComponent(match, isDirectory: true) }
        throw CommandFailure(message: "unknown example '\(name)'. Known examples:\n" + folders.joined(separator: "\n"))
    }

    /// The installed examples (../share/vz/examples), else the resource bundle's.
    static func examplesRoot() -> URL? {
        var roots = search(relative: "../share/\(Product.name)/examples")
        if let root = resourceBundle?.url(forResource: "examples", withExtension: nil) { roots.append(root) }
        return roots.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Every bundled example folder, or none when they are missing.
    static func exampleFolders() -> [String] {
        examplesRoot().map(exampleFolders(in:)) ?? []
    }

    /// Example folders: every folder with a lab.yaml, sorted.
    static func exampleFolders(in root: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.filter {
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent($0).appendingPathComponent("lab.yaml").path
            )
        }.sorted()
    }

    /// The SwiftPM resource bundle, only when it exists. `Bundle.module` calls
    /// fatalError when the bundle is missing, which is the case for installed
    /// copies (make install, release tarball): those use ../share/vz instead.
    static var resourceBundle: Bundle? {
        let name = Product.resourceBundle
        let candidates =
            [Bundle.main.resourceURL, Bundle.main.bundleURL]
            + search(relative: name)
        for case let url? in candidates {
            let bundle = url.lastPathComponent == name ? url : url.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: bundle.path) { return Bundle.module }
        }
        return nil
    }

    static func search(relative: String) -> [URL] {
        let executable = URL(fileURLWithPath: DetachedProcess.executablePath()).deletingLastPathComponent()
        return [executable.appendingPathComponent(relative).standardizedFileURL]
    }
}
