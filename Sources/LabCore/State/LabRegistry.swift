// LabRegistry.swift
//
// Every lab on this Mac, so `vz ls` can list them running or stopped.
// One JSON file per state directory under ~/.vz/labs/ (see DataHome),
// written when the lab starts and kept until `vz destroy`. A lab with a
// `state:` directory elsewhere is recorded here too, so this one directory
// knows every lab. Whether a lab runs is decided by its pid, not the record.

import Foundation

/// ~/.vz/labs/<id>.json: one lab, as last started.
public struct LabRecord: Codable, Sendable, Equatable {
    public var name: String
    public var file: String
    public var state: String
    /// The lab process of the last start.
    public var pid: Int32

    public init(name: String, file: String, state: String, pid: Int32) {
        self.name = name
        self.file = file
        self.state = state
        self.pid = pid
    }
}

/// One lab as `vz ls` shows it.
public struct LabEntry: Sendable, Equatable {
    public var name: String
    /// The lab file. Nil for a state folder found under ~/.vz/state that
    /// has no record (a lab last started by an older vz).
    public var file: String?
    /// The state directory.
    public var state: String
    /// The lab process, while it runs.
    public var pid: Int32?

    public var isRunning: Bool { pid != nil }
}

public struct LabRegistry: Sendable {
    public let root: URL
    /// Default state directories, scanned for labs without a record.
    let states: URL
    /// Whether a live pid runs vz. Tests replace it; see LabProcess.runsOurBinary.
    let isLabProcess: @Sendable (Int32) -> Bool

    public init(
        root: URL,
        states: URL = DataHome.state,
        isLabProcess: @escaping @Sendable (Int32) -> Bool = LabProcess.runsOurBinary
    ) {
        self.root = root
        self.states = states
        self.isLabProcess = isLabProcess
    }

    public static var shared: LabRegistry {
        LabRegistry(root: DataHome.labs)
    }

    public func register(_ record: LabRecord) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
        try data.write(to: file(for: record.state), options: .atomic)
    }

    /// Forgets a lab. `vz destroy` calls it; a lab that only stopped stays listed.
    public func unregister(state: String) {
        try? FileManager.default.removeItem(at: file(for: state))
    }

    /// Every lab, running or stopped, sorted by name: the records, plus state
    /// folders under ~/.vz/state without one. Drops records whose state
    /// directory is gone (destroyed or cleaned) and records that cannot be read.
    public func list() -> [LabEntry] {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        var labs: [LabEntry] = []
        var known = Set<String>()
        let decoder = JSONDecoder()
        for name in names.sorted() where name.hasSuffix(".json") {
            let url = root.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url),
                let record = try? decoder.decode(LabRecord.self, from: data),
                Self.isDirectory(record.state)
            else {
                try? fm.removeItem(at: url)
                continue
            }
            let state = URL(fileURLWithPath: record.state).standardizedFileURL.path
            known.insert(state)
            labs.append(
                LabEntry(
                    name: record.name,
                    file: record.file,
                    state: state,
                    pid: runningPID(state, expected: record.pid)
                )
            )
        }
        for name in (try? fm.contentsOfDirectory(atPath: states.path)) ?? [] where !name.hasPrefix(".") {
            let state = states.appendingPathComponent(name).standardizedFileURL.path
            guard Self.isDirectory(state), !known.contains(state) else { continue }
            labs.append(LabEntry(name: name, file: nil, state: state, pid: runningPID(state, expected: nil)))
        }
        return labs.sorted { ($0.name, $0.state) < ($1.name, $1.state) }
    }

    /// The labs whose lab process runs now.
    public func running() -> [LabEntry] {
        list().filter(\.isRunning)
    }

    /// The pid in <state>/lab.pid when it is alive, runs vz and, when
    /// given, is the pid the record expects.
    func runningPID(_ state: String, expected: Int32?) -> Int32? {
        let pidFile = StateDirectory(root: URL(fileURLWithPath: state)).pidFile
        guard let pid = LabProcess.readPID(at: pidFile), LabProcess.isAlive(pid), isLabProcess(pid) else { return nil }
        if let expected, expected != pid { return nil }
        return pid
    }

    static func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    func file(for state: String) -> URL {
        let id = String(StableIdentifiers.fnv1a64(state), radix: 16)
        return root.appendingPathComponent("\(id).json")
    }
}

/// Checks on a lab's state directory, for `vz validate` and `up`.
public enum LabFolderRules {
    /// Longest control socket path macOS accepts (sun_path is 104 bytes with the NUL).
    public static let maxSocketPath = 103

    public static func issues(for loaded: LoadedLab) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        let folder = loaded.stateDirectory.root.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let labFileFolder = loaded.directory.standardizedFileURL.path

        // `vz destroy` deletes the state directory: it must never hold the lab file or anything above it.
        let protected = [
            labFileFolder, home, "/", DataHome.root.standardizedFileURL.path,
            DataHome.labs.standardizedFileURL.path,
        ]
        if protected.contains(folder) || labFileFolder.hasPrefix(folder + "/") {
            issues.append(
                ValidationIssue(
                    .error,
                    "state",
                    "\(folder) cannot be the state directory: \(Product.name) destroy deletes it, and it holds the lab file or your files. "
                        + "Use a folder of its own, for example \(Product.dataDirectory)-state"
                )
            )
        }

        let socket = loaded.stateDirectory.controlSocket.path
        if socket.utf8.count > maxSocketPath {
            issues.append(
                ValidationIssue(
                    .error,
                    "state",
                    "the state directory path is too long for its control socket (\(socket.utf8.count) of \(maxSocketPath) bytes): \(socket). "
                        + "Use a shorter state: path or lab name"
                )
            )
        }
        return issues
    }
}
