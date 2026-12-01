// MachineAssembly.swift
//
// The machine being built. Parts add devices to it; finish() writes the
// device lists into the Virtualization configuration and validates it.
// Lists are collected here because Virtualization takes each list whole.

import DiskImageKit
import Foundation
import LabCore
import Virtualization

@MainActor
public final class MachineAssembly {
    public let node: Node
    public let lab: LoadedLab
    public let state: NodeStateDirectory

    let configuration = VZVirtualMachineConfiguration()
    var storage: [VZStorageDeviceConfiguration] = []
    var usbDevices: [any VZUSBDeviceConfiguration] = []
    var needsUSBController = false
    var shares: [VZDirectorySharingDeviceConfiguration] = []
    var networkDevices: [VZNetworkDeviceConfiguration] = []
    var serialPorts: [VZSerialPortConfiguration] = []
    var graphics: [VZGraphicsDeviceConfiguration] = []
    var keyboards: [VZKeyboardConfiguration] = []
    var pointingDevices: [VZPointingDeviceConfiguration] = []
    var consoleDevices: [VZConsoleDeviceConfiguration] = []
    var audio: [VZAudioDeviceConfiguration] = []

    /// Kept alive for the life of the VM.
    var images: [DiskImage] = []
    var usbDisks: [BuiltUSBDisk] = []
    var nics: [BuiltNIC] = []
    var passthrough: [USBDevice: UUID] = [:]

    init(node: Node, lab: LoadedLab) throws {
        self.node = node
        self.lab = lab
        self.state = lab.stateDirectory.node(node.name)
        try FileManager.default.createDirectory(at: state.root, withIntermediateDirectories: true)
    }

    func finish() throws -> VZVirtualMachineConfiguration {
        configuration.storageDevices = storage
        if needsUSBController || !usbDevices.isEmpty {
            let controller = VZXHCIControllerConfiguration()
            controller.usbDevices = usbDevices
            configuration.usbControllers = [controller]
        }
        configuration.directorySharingDevices = shares
        configuration.networkDevices = networkDevices
        configuration.serialPorts = serialPorts
        configuration.graphicsDevices = graphics
        configuration.keyboards = keyboards
        configuration.pointingDevices = pointingDevices
        configuration.consoleDevices = consoleDevices
        configuration.audioDevices = audio
        do {
            try configuration.validate()
        } catch {
            throw RuntimeError.configuration(node: node.name, message: error.localizedDescription)
        }
        return configuration
    }
}
