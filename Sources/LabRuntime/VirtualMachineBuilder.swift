// VirtualMachineBuilder.swift
//
// Node + MachinePlan -> VZVirtualMachineConfiguration. The plan comes from
// the node's platform (firmware, console, display, first-boot setup); the
// rest comes from the lab file (LabHardware). Every part installs itself, in
// this order: firmware, lab hardware, console, display, setup.

import DiskImageKit
import Foundation
import LabCore
import Virtualization
import vmnet

/// What a NIC is plugged into when the VM is built.
enum NICPlug {
    case none
    case network(vmnet_network_ref)
    case cable(FileHandle, mtu: Int)
}

struct BuiltNIC {
    let name: String
    /// Nil when the interface is not attached to a switch or a link.
    let attachment: VZNetworkDeviceAttachment?
}

struct BuiltUSBDisk {
    let index: Int
    let uuid: UUID
    /// Set when the disk is not inserted at boot. The VM creates the others.
    let cold: VZUSBMassStorageDevice?
}

@MainActor
struct BuiltNode {
    let node: Node
    let configuration: VZVirtualMachineConfiguration
    let console: any ConsolePart
    let display: any DisplayPart
    let install: (any InstallStep)?
    let nics: [BuiltNIC]
    let usbDisks: [BuiltUSBDisk]
    let passthrough: [USBDevice: UUID]
    let images: [DiskImage]
}

@MainActor
enum VirtualMachineBuilder {
    static func build(
        node: Node,
        plan: MachinePlan,
        loaded: LoadedLab,
        plugs: [String: NICPlug],
        passthrough claimed: [USBDevice: VZUSBPassthroughDeviceConfiguration] = [:]
    ) throws -> BuiltNode {
        let machine = try MachineAssembly(node: node, lab: loaded)
        let parts: [any MachinePart] =
            plan.firmware
            + LabHardware.parts(for: node, plugs: plugs, claimed: claimed)
            + [plan.console, plan.display]
            + plan.setup
        for part in parts {
            try part.install(into: machine)
        }
        return BuiltNode(
            node: node,
            configuration: try machine.finish(),
            console: plan.console,
            display: plan.display,
            install: plan.install,
            nics: machine.nics,
            usbDisks: machine.usbDisks,
            passthrough: machine.passthrough,
            images: machine.images
        )
    }

    static func attachment(_ plug: NICPlug) -> VZNetworkDeviceAttachment? {
        switch plug {
        case .none:
            return nil
        case .network(let network):
            return VZVmnetNetworkDeviceAttachment(network: network)
        case .cable(let handle, let mtu):
            let attachment = VZFileHandleNetworkDeviceAttachment(fileHandle: handle)
            attachment.maximumTransmissionUnit = mtu
            return attachment
        }
    }
}
