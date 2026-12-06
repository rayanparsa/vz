// MacOS.swift
//
// Engine parts for macOS guests. A macOS VM is a different kind of machine:
// the Mac platform (hardware model, machine identifier, auxiliary storage),
// the macOS boot loader, Mac graphics and input, and a one-time install from
// an IPSW restore image. The apple platform in LabOS picks these parts;
// no other code knows a node runs macOS.
//
// Per-node files (see the NodeStateDirectory extension below), all removed by
// `vz node reset`:
//   mac-hardware-model   chosen from the restore image when installing
//   mac-machine-id       this Mac's identity
//   mac-aux-storage      its NVRAM
//   macos-installed      written when the install has finished
//   macos-first-start    written when the first start (creating the account) has succeeded

import Foundation
import LabCore
import Virtualization

/// The apple platform's files in a node's state directory.
extension NodeStateDirectory {
    /// VZMacHardwareModel chosen from the restore image at install time.
    public var macHardwareModel: URL { root.appendingPathComponent("mac-hardware-model") }

    /// Serialized VZMacMachineIdentifier.
    public var macMachineIdentifier: URL { root.appendingPathComponent("mac-machine-id") }

    /// VZMacAuxiliaryStorage (the Mac's NVRAM).
    public var macAuxiliaryStorage: URL { root.appendingPathComponent("mac-aux-storage") }

    /// Written when the installer has finished.
    public var macInstalled: URL { root.appendingPathComponent("macos-installed") }

    /// Written when the first start after the install has succeeded.
    public var macFirstStarted: URL { root.appendingPathComponent("macos-first-start") }

    /// Everything above: `vz node reset` deletes these, so the next start installs again.
    public static let macFileNames: Set<String> = [
        "mac-hardware-model", "mac-machine-id", "mac-aux-storage", "macos-installed", "macos-first-start",
    ]
}

/// The account macOS creates on its first boot, without Setup Assistant
/// (VZMacGuestProvisioningOptions, macOS 27 guests).
public struct MacAccount: Sendable, Equatable {
    public var username: String
    public var password: String
    /// Shown on the login window. Default: the username.
    public var fullName: String?
    /// Turn on Remote Login (SSH).
    public var ssh: Bool

    public init(username: String, password: String, fullName: String? = nil, ssh: Bool = true) {
        self.username = username
        self.password = password
        self.fullName = fullName
        self.ssh = ssh
    }
}

/// Apple's Mac platform and the macOS boot loader. Reads what MacOSInstall
/// wrote; a node that was never prepared cannot be built.
public struct MacPlatformBoot: MachinePart {
    public init() {}

    public func install(into machine: MachineAssembly) throws {
        let state = machine.state
        let node = machine.node.name
        guard let data = try? Data(contentsOf: state.macHardwareModel),
            let model = VZMacHardwareModel(dataRepresentation: data)
        else {
            throw RuntimeError.configuration(node: node, message: "macOS has not been prepared for this node")
        }
        guard model.isSupported else {
            throw RuntimeError.host("node '\(node)': this Mac cannot run the macOS version installed on it")
        }
        let platform = VZMacPlatformConfiguration()
        platform.hardwareModel = model
        platform.machineIdentifier = try Self.machineIdentifier(at: state.macMachineIdentifier)
        platform.auxiliaryStorage = VZMacAuxiliaryStorage(url: state.macAuxiliaryStorage)
        machine.configuration.platform = platform
        machine.configuration.bootLoader = VZMacOSBootLoader()
    }

    static func machineIdentifier(at url: URL) throws -> VZMacMachineIdentifier {
        if let data = try? Data(contentsOf: url), let identifier = VZMacMachineIdentifier(dataRepresentation: data) {
            return identifier
        }
        let identifier = VZMacMachineIdentifier()
        try identifier.dataRepresentation.write(to: url)
        return identifier
    }
}

/// Mac graphics, with a Mac keyboard and a trackpad (plus a USB pointer, for
/// the installer and older guests). One display per lab-file display.
public struct MacGraphicsDisplay: DisplayPart {
    public let displays: [LabCore.Display]

    public init(_ displays: [LabCore.Display]) {
        self.displays = displays
    }

    public func install(into machine: MachineAssembly) throws {
        let graphics = VZMacGraphicsDeviceConfiguration()
        graphics.displays = displays.map {
            VZMacGraphicsDisplayConfiguration(widthInPixels: $0.width, heightInPixels: $0.height, pixelsPerInch: 80)
        }
        machine.graphics = [graphics]
        machine.keyboards = [VZMacKeyboardConfiguration()]
        machine.pointingDevices = [VZMacTrackpadConfiguration(), VZUSBScreenCoordinatePointingDeviceConfiguration()]
    }

    public func open(node: String, vm: VZVirtualMachine, in host: DisplayHost) throws {
        host.open(node: node, vm: vm, display: displays[0])
    }
}

/// Installs macOS from an IPSW the first time a node starts, and creates the
/// user account on the first boot when one is given (macOS 27 guests).
public struct MacOSInstall: InstallStep {
    /// The IPSW restore image. Nil when the node lists none: fine once
    /// macOS is installed, an error before.
    public let restoreImage: URL?
    public let account: MacAccount?

    public init(restoreImage: URL?, account: MacAccount?) {
        self.restoreImage = restoreImage
        self.account = account
    }

    /// Picks the hardware model from the restore image and creates the
    /// auxiliary storage. Does nothing once macOS is installed.
    public func prepare(for node: Node, in lab: LoadedLab) async throws {
        let state = lab.stateDirectory.node(node.name)
        if !isNeeded(state) { return }
        guard let restoreImage else {
            throw RuntimeError.configuration(
                node: node.name,
                message: "macOS is not installed yet and the node lists no restore image. "
                    + "Run \(Product.name) image pull ipsw macos and add the .ipsw it writes to disks"
            )
        }
        if FileManager.default.fileExists(atPath: state.macHardwareModel.path) { return }
        try FileManager.default.createDirectory(at: state.root, withIntermediateDirectories: true)
        let info = try await MacRestoreImages.inspect(restoreImage)
        guard node.cpus >= info.minimumCPUs, node.memory.bytes >= info.minimumMemory else {
            throw RuntimeError.configuration(
                node: node.name,
                message:
                    "\(info.title) needs at least \(info.minimumCPUs) cpus and \(ByteSize(bytes: info.minimumMemory)) of memory"
            )
        }
        guard let model = VZMacHardwareModel(dataRepresentation: info.hardwareModel) else {
            throw RuntimeError.configuration(node: node.name, message: "the restore image has no usable hardware model")
        }
        do {
            _ = try VZMacAuxiliaryStorage(
                creatingStorageAt: state.macAuxiliaryStorage,
                hardwareModel: model,
                options: [.allowOverwrite]
            )
            try info.hardwareModel.write(to: state.macHardwareModel)
            try? FileManager.default.removeItem(at: state.macInstalled)
            try? FileManager.default.removeItem(at: state.macFirstStarted)
        } catch {
            throw RuntimeError.configuration(
                node: node.name,
                message: "cannot prepare macOS: \(error.localizedDescription)"
            )
        }
    }

    public func isNeeded(_ state: NodeStateDirectory) -> Bool {
        !FileManager.default.fileExists(atPath: state.macInstalled.path)
    }

    public func install(
        _ vm: VZVirtualMachine,
        state: NodeStateDirectory,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws {
        guard let restoreImage else {
            throw RuntimeError.io("macOS cannot be installed: the node lists no restore image")
        }
        let installer = VZMacOSInstaller(virtualMachine: vm, restoringFromImageAt: restoreImage)
        let watcher = Task { @MainActor in
            while !Task.isCancelled {
                progress(installer.progress.fractionCompleted)
                try? await Task.sleep(for: .seconds(2))
            }
        }
        defer { watcher.cancel() }
        try await installer.install()
        // The installer can return with the VM still running; the first start needs it stopped.
        if vm.state != .stopped {
            try await vm.stop()
        }
        progress(1)
        try Data().write(to: state.macInstalled)
    }

    public func needsFirstStart(_ state: NodeStateDirectory) -> Bool {
        !FileManager.default.fileExists(atPath: state.macFirstStarted.path)
    }

    /// The first boot after the install. With an account, macOS creates it
    /// instead of running Setup Assistant.
    public func firstStart(_ vm: VZVirtualMachine, state: NodeStateDirectory) async throws {
        if let account {
            let provisioning = VZMacGuestProvisioningOptions()
            provisioning.username = account.username
            provisioning.password = account.password
            provisioning.fullName = account.fullName ?? account.username
            provisioning.enablesRemoteLogin = account.ssh
            let options = VZMacOSVirtualMachineStartOptions()
            try options.setGuestProvisioning(provisioning)
            try await vm.start(options: options)
        } else {
            try await vm.start()
        }
        try Data().write(to: state.macFirstStarted)
    }
}

/// Finding and checking macOS restore images. The macOS image maker uses it
/// to download; MacOSInstall uses it before installing.
@MainActor
public enum MacRestoreImages {
    public struct Info: Sendable {
        public let url: URL
        public let build: String
        /// For example "26.1".
        public let version: String
        /// For example "macOS 27.2.1 Golden Gate", like "Debian 13 trixie".
        public let title: String
        /// The serialized VZMacHardwareModel to install with.
        public let hardwareModel: Data
        public let minimumCPUs: Int
        public let minimumMemory: UInt64
    }

    /// The newest macOS this Mac can run, as Apple's catalog lists it.
    public static func latestSupported() async throws -> Info {
        let image: VZMacOSRestoreImage
        do {
            image = try await VZMacOSRestoreImage.latestSupported
        } catch {
            throw RuntimeError.host(
                "cannot ask Apple for the latest macOS restore image: \(error.localizedDescription)"
            )
        }
        return try info(image, source: "Apple's catalog")
    }

    /// Opens a local IPSW and checks that this Mac can run it.
    public static func inspect(_ file: URL) async throws -> Info {
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw RuntimeError.io("no macOS restore image at \(file.path). Run \(Product.name) image pull ipsw macos")
        }
        let image: VZMacOSRestoreImage
        do {
            image = try await VZMacOSRestoreImage.image(from: file)
        } catch {
            throw RuntimeError.io(
                "\(file.lastPathComponent) is not a macOS restore image: \(error.localizedDescription)"
            )
        }
        return try info(image, source: file.lastPathComponent)
    }

    private static func info(_ image: VZMacOSRestoreImage, source: String) throws -> Info {
        let v = image.operatingSystemVersion
        let version =
            v.patchVersion == 0
            ? "\(v.majorVersion).\(v.minorVersion)" : "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        let title = title(version: version, major: v.majorVersion)
        guard image.isSupported, let requirements = image.mostFeaturefulSupportedConfiguration,
            requirements.hardwareModel.isSupported
        else {
            throw RuntimeError.host("this Mac cannot run \(title) (\(image.buildVersion)) from \(source)")
        }
        return Info(
            url: image.url,
            build: image.buildVersion,
            version: version,
            title: title,
            hardwareModel: requirements.hardwareModel.dataRepresentation,
            minimumCPUs: requirements.minimumSupportedCPUCount,
            minimumMemory: requirements.minimumSupportedMemorySize
        )
    }

    /// Apple's restore images carry no marketing name. Add each year's name here.
    nonisolated static let names = [
        12: "Monterey", 13: "Ventura", 14: "Sonoma", 15: "Sequoia", 26: "Tahoe", 27: "Golden Gate",
    ]

    nonisolated static func title(version: String, major: Int) -> String {
        names[major].map { "macOS \(version) \($0)" } ?? "macOS \(version)"
    }
}
