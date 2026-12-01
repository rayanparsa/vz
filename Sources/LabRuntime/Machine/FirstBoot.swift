// FirstBoot.swift
//
// First-boot setup parts. Installed after the disks, so a seed disk comes
// after the node's own disks.

import Foundation
import LabCore
import Virtualization

/// A cloud-init NoCloud seed: a read-only ISO labelled "cidata", built from
/// a user-data file or a seed directory, for cloud-init in the guest.
public struct NoCloudSeed: MachinePart {
    /// The lab file's `init`, relative to the lab file.
    public let path: String

    public init(path: String) {
        self.path = path
    }

    public func install(into machine: MachineAssembly) throws {
        let iso = try CloudInitSeed.build(initPath: path, node: machine.node.name, loaded: machine.lab)
        machine.storage.append(try DiskBuilder.seed(iso))
    }
}
