// LabHardware.swift
//
// Parts that come from the lab file, the same for every platform: CPU and
// memory, disks, USB, shares, NICs, clipboard, sound, entropy and balloon.
// The engine picks them; platforms only validate what they cannot use.

import Foundation
import LabCore
import Virtualization

@MainActor
enum LabHardware {
    /// The parts for one node, in install order. Lab-file switches (sound,
    /// clipboard, ...) are read here once, so no part checks another.
    static func parts(
        for node: Node,
        plugs: [String: NICPlug],
        claimed: [USBDevice: VZUSBPassthroughDeviceConfiguration]
    ) -> [any MachinePart] {
        var parts: [any MachinePart] = [
            Resources(cpus: node.cpus, memory: node.memory),
            Disks(disks: node.disks),
            USBPassthrough(devices: node.usb, claimed: claimed),
            Shares(shares: node.shares, rosetta: node.rosetta),
            NICs(interfaces: node.interfaces, plugs: plugs),
            EntropyAndBalloon(),
        ]
        if node.clipboard { parts.append(Clipboard()) }
        if let sound = node.sound, sound.isEnabled { parts.append(Sound(sound)) }
        return parts
    }
}

struct Resources: MachinePart {
    let cpus: Int
    let memory: ByteSize

    func install(into machine: MachineAssembly) throws {
        let maxCPUs = VZVirtualMachineConfiguration.maximumAllowedCPUCount
        guard cpus <= maxCPUs else {
            throw RuntimeError.configuration(
                node: machine.node.name,
                message: "cpus \(cpus) is more than this Mac allows (\(maxCPUs))"
            )
        }
        machine.configuration.cpuCount = cpus
        machine.configuration.memorySize = memory.bytes
    }
}

/// The lab file's disks, in order. USB disks need the USB controller and can
/// start ejected. Files that are not disk images (an IPSW, which the apple
/// platform reads itself) are skipped; the others keep their index.
struct Disks: MachinePart {
    let disks: [Disk]

    func install(into machine: MachineAssembly) throws {
        for (index, disk) in disks.enumerated() {
            let file = disk.path ?? disk.storage.flatMap { machine.lab.lab.storages[$0]?.path }
            if let file, Disk.Format(path: file)?.isAttachable == false { continue }
            let prepared = try DiskBuilder.prepare(disk, index: index, node: machine.node, loaded: machine.lab)
            if let image = prepared.image { machine.images.append(image) }
            guard let usb = prepared.device as? VZUSBMassStorageDeviceConfiguration else {
                machine.storage.append(prepared.device)
                continue
            }
            machine.needsUSBController = true
            if disk.isConnectedAtBoot {
                machine.storage.append(prepared.device)
                machine.usbDisks.append(BuiltUSBDisk(index: index, uuid: usb.uuid, cold: nil))
            } else {
                machine.usbDisks.append(
                    BuiltUSBDisk(index: index, uuid: usb.uuid, cold: VZUSBMassStorageDevice(configuration: usb))
                )
            }
        }
    }
}

/// Host USB devices given to the node at boot.
struct USBPassthrough: MachinePart {
    let devices: [USBDevice]
    let claimed: [USBDevice: VZUSBPassthroughDeviceConfiguration]

    func install(into machine: MachineAssembly) throws {
        for device in devices {
            guard let config = claimed[device] else {
                throw RuntimeError.io("node '\(machine.node.name)': USB device \(device) is not available")
            }
            machine.passthrough[device] = config.uuid
            machine.usbDevices.append(config)
        }
    }
}

/// VirtioFS folders, and Rosetta when asked for.
struct Shares: MachinePart {
    let shares: [Share]
    let rosetta: Bool

    func install(into machine: MachineAssembly) throws {
        for share in shares {
            let url = machine.lab.resolve(share.path)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue
            else {
                throw RuntimeError.io("node '\(machine.node.name)': share '\(share.tag)' folder not found: \(url.path)")
            }
            let device = VZVirtioFileSystemDeviceConfiguration(tag: share.tag)
            device.share = VZSingleDirectoryShare(directory: VZSharedDirectory(url: url, readOnly: share.readOnly))
            machine.shares.append(device)
        }
        guard rosetta else { return }
        switch VZLinuxRosettaDirectoryShare.availability {
        case .installed:
            let device = VZVirtioFileSystemDeviceConfiguration(tag: "rosetta")
            device.share = try VZLinuxRosettaDirectoryShare()
            machine.shares.append(device)
        case .notInstalled:
            throw RuntimeError.host("Rosetta is not installed. Run: softwareupdate --install-rosetta")
        default:
            throw RuntimeError.host("Rosetta is not supported on this Mac")
        }
    }
}

/// NICs in list order (= PCI order in the guest). The attachment is kept even
/// when the cable starts unplugged, so `port up` can put it back.
struct NICs: MachinePart {
    let interfaces: [Interface]
    let plugs: [String: NICPlug]

    func install(into machine: MachineAssembly) throws {
        let node = machine.node.name
        for interface in interfaces {
            let nic = VZVirtioNetworkDeviceConfiguration()
            let mac = StableIdentifiers.effectiveMAC(lab: machine.lab.lab.name, node: node, interface: interface)
            guard let address = VZMACAddress(string: mac.description) else {
                throw RuntimeError.configuration(node: node, message: "invalid MAC \(mac)")
            }
            nic.macAddress = address
            let plug = VirtualMachineBuilder.attachment(plugs["\(node)/\(interface.name)"] ?? NICPlug.none)
            machine.nics.append(BuiltNIC(name: interface.name, attachment: plug))
            if interface.isConnectedAtBoot {
                nic.attachment = plug
            }
            machine.networkDevices.append(nic)
        }
    }
}

/// Shared clipboard through the SPICE agent port.
struct Clipboard: MachinePart {
    func install(into machine: MachineAssembly) throws {
        let port = VZVirtioConsolePortConfiguration()
        port.name = VZSpiceAgentPortAttachment.spiceAgentPortName
        port.isConsole = false
        let spice = VZSpiceAgentPortAttachment()
        spice.sharesClipboard = true
        port.attachment = spice
        let device = VZVirtioConsoleDeviceConfiguration()
        device.ports[0] = port
        machine.consoleDevices.append(device)
    }
}

/// Virtio sound bound to the Mac's default devices.
struct Sound: MachinePart {
    let sound: LabCore.Sound

    init(_ sound: LabCore.Sound) {
        self.sound = sound
    }

    func install(into machine: MachineAssembly) throws {
        let device = VZVirtioSoundDeviceConfiguration()
        var streams: [VZVirtioSoundDeviceStreamConfiguration] = []
        if sound.output {
            let output = VZVirtioSoundDeviceOutputStreamConfiguration()
            output.sink = VZHostAudioOutputStreamSink()
            streams.append(output)
        }
        if sound.input {
            let input = VZVirtioSoundDeviceInputStreamConfiguration()
            input.source = VZHostAudioInputStreamSource()
            streams.append(input)
        }
        device.streams = streams
        machine.audio.append(device)
    }
}

/// Always present: entropy and the memory balloon (`vz node memory`).
struct EntropyAndBalloon: MachinePart {
    func install(into machine: MachineAssembly) throws {
        machine.configuration.entropyDevices = [VZVirtioEntropyDeviceConfiguration()]
        machine.configuration.memoryBalloonDevices = [VZVirtioTraditionalMemoryBalloonDeviceConfiguration()]
    }
}
