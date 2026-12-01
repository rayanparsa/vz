// CloudInitSeed.swift
//
// Builds the read-only cidata ISO from a user-data file or a seed directory
// (NoCloud datasource). cloud-init finds it by its volume label "cidata".

import Foundation
import LabCore

enum CloudInitSeed {
    static let seedFiles = ["user-data", "meta-data", "network-config", "vendor-data"]

    /// Writes <state>/<node>/cidata.iso and returns its URL.
    static func build(initPath: String, node: String, loaded: LoadedLab) throws -> URL {
        let source = loaded.resolve(initPath)
        let state = loaded.stateDirectory.node(node)
        let staging = state.root.appendingPathComponent("cidata", isDirectory: true)
        let fm = FileManager.default

        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)

        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isDirectory) else {
            throw RuntimeError.io("node '\(node)': init not found: \(source.path)")
        }
        if isDirectory.boolValue {
            for name in seedFiles {
                let file = source.appendingPathComponent(name)
                if fm.fileExists(atPath: file.path) {
                    try fm.copyItem(at: file, to: staging.appendingPathComponent(name))
                }
            }
        } else {
            try fm.copyItem(at: source, to: staging.appendingPathComponent("user-data"))
        }

        let metaData = staging.appendingPathComponent("meta-data")
        if !fm.fileExists(atPath: metaData.path) {
            let id = StableIdentifiers.instanceID(lab: loaded.lab.name, node: node)
            try "instance-id: \(id)\nlocal-hostname: \(node)\n".write(to: metaData, atomically: true, encoding: .utf8)
        }
        guard fm.fileExists(atPath: staging.appendingPathComponent("user-data").path) else {
            throw RuntimeError.io("node '\(node)': init directory has no user-data: \(source.path)")
        }

        let iso = state.cidata
        try? fm.removeItem(at: iso)
        try Shell.run(
            "/usr/bin/hdiutil",
            ["makehybrid", "-quiet", "-iso", "-joliet", "-default-volume-name", "cidata", "-o", iso.path, staging.path]
        )
        return iso
    }
}
