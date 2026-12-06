// MachinePart.swift
//
// A virtual machine is assembled from parts. Each part installs itself into a
// MachineAssembly; the builder only loops over them, so it has no branch per
// platform or operating system.
//
// Who chooses which parts:
//   - the lab file decides the hardware: CPU, memory, disks, NICs, shares,
//     USB, sound, clipboard (LabHardware, chosen by the engine);
//   - the node's platform decides the rest through a MachinePlan: firmware,
//     console, display, first-boot setup and any install step. Platforms live
//     in LabOS; the engine sees them only through MachinePlanner, injected
//     by the caller.

import Foundation
import LabCore
import Virtualization

/// One piece of a virtual machine.
@MainActor
public protocol MachinePart {
    func install(into machine: MachineAssembly) throws
}

/// How the user reaches a node's text console. NoConsole is a real answer,
/// not a missing value: it explains what to use instead.
@MainActor
public protocol ConsolePart: MachinePart {
    /// False when attaching always fails, so the CLI can suggest something else.
    var isAvailable: Bool { get }
    /// The console of a running node. Throws when the node has none.
    func multiplexer() throws -> ConsoleMultiplexer
    /// Called once the VM exists, and when the lab stops.
    func start()
    func close()
}

/// How the user sees a node's screen.
@MainActor
public protocol DisplayPart: MachinePart {
    func open(node: String, vm: VZVirtualMachine, in host: DisplayHost) throws
}

/// Work an OS needs before its first normal boot, such as installing macOS
/// from a restore image. The runner calls the steps in order:
///   prepare()      before the configuration is built (may read the image)
///   isNeeded()     after the VM exists; false once installed
///   install()      with the stopped VM, in the background; reports progress
///   firstStart()   starts the VM after the install (may pass start options)
/// A first start that failed is tried again on the next start: needsFirstStart().
@MainActor
public protocol InstallStep {
    func prepare(for node: Node, in lab: LoadedLab) async throws
    func isNeeded(_ state: NodeStateDirectory) -> Bool
    func install(_ vm: VZVirtualMachine, state: NodeStateDirectory, progress: @escaping @MainActor (Double) -> Void)
        async throws
    func needsFirstStart(_ state: NodeStateDirectory) -> Bool
    func firstStart(_ vm: VZVirtualMachine, state: NodeStateDirectory) async throws
}

/// The platform-specific half of a machine, chosen by the node's platform.
@MainActor
public struct MachinePlan {
    /// Platform and boot loader.
    public var firmware: [any MachinePart]
    public var console: any ConsolePart
    public var display: any DisplayPart
    /// First-boot setup, installed after the disks (for example a cloud-init seed).
    public var setup: [any MachinePart]
    /// Run before the first normal boot, when the OS has to be installed first.
    public var install: (any InstallStep)?

    public init(
        firmware: [any MachinePart],
        console: any ConsolePart,
        display: any DisplayPart,
        setup: [any MachinePart] = [],
        install: (any InstallStep)? = nil
    ) {
        self.firmware = firmware
        self.console = console
        self.display = display
        self.setup = setup
        self.install = install
    }
}

/// Turns a node into its MachinePlan. The CLI injects the one backed by the
/// platform table; tests can inject their own.
@MainActor
public protocol MachinePlanner {
    func plan(for node: Node, in lab: LoadedLab) throws -> MachinePlan
}
