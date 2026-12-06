// StateDirectory.swift
//
// Layout of the state directory:
//
//   <state>/
//   ├── control.sock
//   ├── lab.pid
//   └── <node>/
//       ├── disk<N>.overlay.<ext>
//       ├── disk<N>.cache.asif
//       ├── cidata.iso
//       ├── console-<yyyyMMdd-HHmmss>.log
//       └── platform files: efi-vars.fd and machine-id (generic),
//           mac-*, macos-installed and macos-first-start (apple)

import Foundation

public struct StateDirectory: Sendable, Equatable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// Default state of a lab: ~/.vz/state/<lab> (see DataHome).
    /// Kept out of the lab's folder so labs in the same folder never share
    /// state, and lab folders (git repos, examples) stay clean.
    public static func defaultRoot(lab: String) -> URL {
        DataHome.state.appendingPathComponent(lab, isDirectory: true)
    }

    /// Unix socket served by the background lab process.
    public var controlSocket: URL { root.appendingPathComponent("control.sock") }

    /// PID of the background lab process.
    public var pidFile: URL { root.appendingPathComponent("lab.pid") }

    /// stdout and stderr of the background lab process.
    public var logFile: URL { root.appendingPathComponent("lab.log") }

    public func node(_ name: String) -> NodeStateDirectory {
        NodeStateDirectory(root: root.appendingPathComponent(name, isDirectory: true))
    }
}

public struct NodeStateDirectory: Sendable, Equatable {
    public let root: URL

    /// VZEFIVariableStore of the node.
    public var efiVariables: URL { root.appendingPathComponent("efi-vars.fd") }

    /// Serialized VZGenericMachineIdentifier.
    public var machineIdentifier: URL { root.appendingPathComponent("machine-id") }

    /// cloud-init seed disk.
    public var cidata: URL { root.appendingPathComponent("cidata.iso") }

    /// Private overlay of disk `index` (position in `disks`).
    public func overlay(disk index: Int, extension ext: String = "asif") -> URL {
        root.appendingPathComponent("disk\(index).overlay.\(ext)")
    }

    /// Cache layer of disk `index`.
    public func cache(disk index: Int) -> URL { root.appendingPathComponent("disk\(index).cache.asif") }

    /// Console log file for a boot that started at `date`.
    public func consoleLog(startedAt date: Date) -> URL {
        root.appendingPathComponent("console-\(Self.timestamp(date)).log")
    }

    /// Console logs, newest first.
    public func consoleLogs() -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return
            names
            .filter { $0.hasPrefix("console-") && $0.hasSuffix(".log") }
            .sorted(by: >)
            .map { root.appendingPathComponent($0) }
    }

    /// Files removed by `vz node reset`: everything that makes the node
    /// differ from its base. Disk layers and the seed are the same for every
    /// node; `platformFiles` are the names the node's platform adds (its
    /// firmware state, an install marker, ...).
    public func resettableFiles(platformFiles: Set<String>) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        let resettable = names.filter {
            $0 == "cidata.iso" || $0.contains(".overlay.") || $0.contains(".cache.") || platformFiles.contains($0)
        }
        return resettable.sorted().map { root.appendingPathComponent($0) }
    }

    static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}
