// Displays.swift
//
// Display parts. `vz node display` calls open() on whatever part the
// node has; the window itself (DisplayHost) works for any graphics device.

import Foundation
import LabCore
import Virtualization

/// Virtio graphics, one scanout per display, with a USB keyboard and pointer.
public struct VirtioGraphicsDisplay: DisplayPart {
    public let displays: [LabCore.Display]

    public init(_ displays: [LabCore.Display]) {
        self.displays = displays
    }

    public func install(into machine: MachineAssembly) throws {
        machine.graphics = displays.map { display in
            let graphics = VZVirtioGraphicsDeviceConfiguration()
            graphics.scanouts = [
                VZVirtioGraphicsScanoutConfiguration(widthInPixels: display.width, heightInPixels: display.height)
            ]
            return graphics
        }
        machine.keyboards = [VZUSBKeyboardConfiguration()]
        machine.pointingDevices = [VZUSBScreenCoordinatePointingDeviceConfiguration()]
    }

    public func open(node: String, vm: VZVirtualMachine, in host: DisplayHost) throws {
        host.open(node: node, vm: vm, display: displays[0])
    }
}

/// No graphics at all. Opening explains why.
public struct NoDisplay: DisplayPart {
    public let reason: String

    public init(reason: String) {
        self.reason = reason
    }

    public func install(into machine: MachineAssembly) throws {}

    public func open(node: String, vm: VZVirtualMachine, in host: DisplayHost) throws {
        throw RuntimeError.io("node '\(node)' has no display: \(reason)")
    }
}
