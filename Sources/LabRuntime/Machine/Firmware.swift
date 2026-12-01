// Firmware.swift
//
// Platform and boot loader parts for the generic platform: the generic Arm
// machine with UEFI, which Linux and any other UEFI OS boots on.

import Foundation
import LabCore
import Virtualization

/// Apple's generic Arm platform, with a machine identifier kept per node.
public struct GenericArmPlatform: MachinePart {
    public let nestedVirtualization: Bool

    public init(nestedVirtualization: Bool = false) {
        self.nestedVirtualization = nestedVirtualization
    }

    public func install(into machine: MachineAssembly) throws {
        let platform = VZGenericPlatformConfiguration()
        platform.machineIdentifier = try Self.machineIdentifier(at: machine.state.machineIdentifier)
        if nestedVirtualization {
            guard VZGenericPlatformConfiguration.isNestedVirtualizationSupported else {
                throw RuntimeError.host(
                    "node '\(machine.node.name)': nested virtualization is not supported on this Mac (needs M3 or newer)"
                )
            }
            platform.isNestedVirtualizationEnabled = true
        }
        machine.configuration.platform = platform
    }

    static func machineIdentifier(at url: URL) throws -> VZGenericMachineIdentifier {
        if let data = try? Data(contentsOf: url), let identifier = VZGenericMachineIdentifier(dataRepresentation: data)
        {
            return identifier
        }
        let identifier = VZGenericMachineIdentifier()
        try identifier.dataRepresentation.write(to: url)
        return identifier
    }
}

/// UEFI firmware with its variable store kept per node.
public struct EFIBoot: MachinePart {
    public let secureBoot: Bool

    public init(secureBoot: Bool = false) {
        self.secureBoot = secureBoot
    }

    public func install(into machine: MachineAssembly) throws {
        let bootLoader = VZEFIBootLoader()
        bootLoader.variableStore = try Self.variableStore(
            at: machine.state.efiVariables,
            secureBoot: secureBoot,
            node: machine.node.name
        )
        machine.configuration.bootLoader = bootLoader
    }

    static func variableStore(at url: URL, secureBoot: Bool, node: String) throws -> VZEFIVariableStore {
        let store: VZEFIVariableStore
        if FileManager.default.fileExists(atPath: url.path) {
            store = VZEFIVariableStore(url: url)
        } else {
            store = try VZEFIVariableStore(creatingVariableStoreAt: url)
        }
        guard secureBoot else { return store }
        do {
            if try store.isSecureBootEnabled { return store }
            try store.enrollDefaultSecureBootSignatures()
            try store.enableSecureBootUsingDefaultPlatformKey()
        } catch {
            throw RuntimeError.configuration(node: node, message: "secureBoot: \(error.localizedDescription)")
        }
        return store
    }
}
