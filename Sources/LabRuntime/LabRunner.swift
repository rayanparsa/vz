// LabRunner.swift
//
// Brings a whole lab up and down: creates switches and cables, builds and
// starts VMs, and applies later changes (link, port, media, memory, USB).
// What each VM looks like comes from the injected MachinePlanner (the
// platform adapters); the runner itself has no per-platform code.
// Everything runs on the main actor because VZVirtualMachine objects belong
// to the queue that created them.

import DiskImageKit
import Foundation
import LabCore
import Virtualization
import vmnet

public enum HostFacts {
    public static var nestedVirtualization: Bool {
        VZGenericPlatformConfiguration.isNestedVirtualizationSupported
    }
}

@MainActor
public final class LabRunner {
    public let loaded: LoadedLab
    private let planner: any MachinePlanner
    /// Called with human-readable progress lines.
    public var log: (String) -> Void = { _ in }
    /// Called when every VM has stopped, unless a restart is in progress.
    public var onIdle: (() -> Void)?

    private var networks: [String: vmnet_network_ref] = [:]
    private var cables: [String: Cable] = [:]
    private var guests: [String: Guest] = [:]
    private var guestOrder: [String] = []
    private var delegates: [MachineDelegate] = []
    private var ports: [String: PortBinding] = [:]
    private var linkEnds: [String: [PortBinding]] = [:]
    private var diskImages: [DiskImage] = []
    private var idleSuppressed = 0
    /// Nodes being installed (fraction done), and why an install step failed:
    /// "install failed" or "first start failed".
    private var installing: [String: Double] = [:]
    private var installFailed: [String: String] = [:]
    private let displays = DisplayHost()
    private lazy var forwarder = LocalForwarder { [weak self] message in
        Task { @MainActor in self?.log(message) }
    }

    public init(loaded: LoadedLab, planner: any MachinePlanner) {
        self.loaded = loaded
        self.planner = planner
    }

    public var startedNodes: [String] { guestOrder }

    public var isRunning: Bool {
        !installing.isEmpty || guests.values.contains { isAlive($0.vm.state) }
    }

    /// Starts the given nodes, or all nodes when `names` is empty.
    public func start(nodes names: [String] = []) async throws {
        try Entitlements.requireVirtualization()
        let lab = loaded.lab
        let unknown = names.filter { lab.node(named: $0) == nil }
        guard unknown.isEmpty else {
            throw RuntimeError.io("unknown node: \(unknown.joined(separator: ", "))")
        }
        let selected = names.isEmpty ? lab.nodes : lab.nodes.filter { names.contains($0.name) }
        // Plan every node before creating anything, so a bad plan fails before a VM exists.
        let plans = try selected.map { try planner.plan(for: $0, in: loaded) }
        try FileManager.default.createDirectory(at: loaded.stateDirectory.root, withIntermediateDirectories: true)
        for (node, plan) in zip(selected, plans) {
            try await plan.install?.prepare(for: node, in: loaded)
        }

        let wantedUSB = Array(Set(selected.flatMap(\.usb)))
        let claimed = try await USBAccess.configurations(for: wantedUSB)
        let plugs = try makePlugs(for: selected)

        var built: [BuiltNode] = []
        for (node, plan) in zip(selected, plans) {
            built.append(
                try VirtualMachineBuilder.build(
                    node: node,
                    plan: plan,
                    loaded: loaded,
                    plugs: plugs,
                    passthrough: claimed
                )
            )
        }

        for item in built {
            let vm = VZVirtualMachine(configuration: item.configuration)
            let delegate = MachineDelegate(name: item.node.name) { [weak self] message in
                self?.log(message)
                self?.noteIdle()
            }
            vm.delegate = delegate
            delegates.append(delegate)
            item.console.start()
            diskImages.append(contentsOf: item.images)

            var usbDisks: [Int: VZUSBMassStorageDevice] = [:]
            for disk in item.usbDisks {
                if let cold = disk.cold {
                    usbDisks[disk.index] = cold
                }
            }
            guests[item.node.name] = Guest(
                node: item.node,
                vm: vm,
                console: item.console,
                display: item.display,
                usbDisks: usbDisks,
                passthrough: item.passthrough
            )
            guestOrder.append(item.node.name)
            rememberPorts(item)

            let state = loaded.stateDirectory.node(item.node.name)
            if let step = item.install, step.isNeeded(state) {
                beginInstall(item.node.name, vm: vm, step: step, state: state)
                continue
            }
            log("starting \(item.node.name)")
            do {
                if let step = item.install, step.needsFirstStart(state) {
                    try await step.firstStart(vm, state: state)
                } else {
                    try await vm.start()
                }
            } catch {
                throw RuntimeError.configuration(
                    node: item.node.name,
                    message: "failed to start: \(error.localizedDescription)"
                )
            }
            adoptHotUSBDisks(node: item.node.name, built: item.usbDisks)
        }
        startForwarding()
    }

    public func status(nodes names: [String]) throws -> ControlResult {
        let selected = try resolve(names, allowEmpty: true)
        let leases = (try? String(contentsOfFile: DHCPLeases.path, encoding: .utf8)).map(DHCPLeases.parse) ?? []
        let active =
            (try? String(contentsOfFile: ActiveReservations.path, encoding: .utf8)).map(ActiveReservations.parse) ?? []
        let reports = try selected.map { name in
            let guest = try require(name)
            let interfaces = guest.node.interfaces.enumerated().map { index, interface in
                let mac = StableIdentifiers.effectiveMAC(
                    lab: loaded.lab.name,
                    node: guest.node.name,
                    interface: interface
                )
                let connected =
                    index < guest.vm.networkDevices.count && guest.vm.networkDevices[index].attachment != nil
                let reserved = reservedIP(node: guest.node, interface: interface, mac: mac)
                var found: (ip: IPv4Address, source: AddressSource)?
                if case .switch(let switchName) = interface.attach {
                    found = DHCPLeases.find(
                        in: leases,
                        reservations: active,
                        mac: mac,
                        hostname: guest.node.name,
                        subnet: subnet(ofSwitch: switchName),
                        reserved: reserved.flatMap(IPv4Address.init(parsing:))
                    )
                }
                return InterfaceReport(
                    name: interface.name,
                    mac: mac.description,
                    attach: interface.attach?.description,
                    connected: connected,
                    reservedIP: reserved,
                    ip: found?.ip.description,
                    ipSource: found?.source,
                    reservationActive: reserved.map { _ in active.contains { $0.mac == mac } }
                )
            }
            return NodeReport(
                name: guest.node.name,
                state: stateLabel(guest),
                cpus: guest.node.cpus,
                memory: guest.node.memory.description,
                console: guest.console.isAvailable,
                interfaces: interfaces
            )
        }
        return ControlResult(
            name: loaded.lab.name,
            file: loaded.file.path,
            stateDirectory: loaded.stateDirectory.root.path,
            nodes: reports,
            nodeNames: guestOrder
        )
    }

    public func ping() -> ControlResult {
        var result = (try? status(nodes: [])) ?? ControlResult(name: loaded.lab.name)
        result.ready = true
        result.pid = Int32(ProcessInfo.processInfo.processIdentifier)
        result.name = loaded.lab.name
        result.file = loaded.file.path
        result.stateDirectory = loaded.stateDirectory.root.path
        result.nodeNames = guestOrder
        return result
    }

    public func stop(nodes names: [String] = [], force: Bool = false, timeout: Duration = .seconds(60)) async {
        let selected = names.isEmpty ? guestOrder : names.filter { guests[$0] != nil }
        let targets = selected.compactMap { guests[$0] }
        if !force {
            for guest in targets where guest.vm.state == .running && guest.vm.canRequestStop {
                log("shutting down \(guest.node.name)")
                try? guest.vm.requestStop()
            }
            let deadline = ContinuousClock.now + timeout
            while targets.contains(where: { isAlive($0.vm.state) }), ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        for guest in targets where isAlive(guest.vm.state) && guest.vm.canStop {
            log("powering off \(guest.node.name)")
            try? await guest.vm.stop()
        }
        noteIdle()
    }

    public func restart(nodes names: [String]) async throws {
        let selected = try resolve(names, allowEmpty: false)
        idleSuppressed += 1
        defer { idleSuppressed -= 1 }
        await stop(nodes: selected, force: false, timeout: .seconds(60))
        for name in selected {
            log("starting \(name)")
            do {
                try await guests[name]!.vm.start()
            } catch {
                throw RuntimeError.configuration(node: name, message: "failed to start: \(error.localizedDescription)")
            }
        }
    }

    public func pause(nodes names: [String]) async throws {
        for name in try resolve(names, allowEmpty: false) {
            let vm = try require(name).vm
            guard vm.state == .running else {
                throw RuntimeError.io("node '\(name)' is \(label(vm.state)), not running")
            }
            log("pausing \(name)")
            try await vm.pause()
        }
    }

    public func resume(nodes names: [String]) async throws {
        for name in try resolve(names, allowEmpty: false) {
            let vm = try require(name).vm
            guard vm.state == .paused else {
                throw RuntimeError.io("node '\(name)' is \(label(vm.state)), not paused")
            }
            log("resuming \(name)")
            try await vm.resume()
        }
    }

    public func setLink(_ name: String, up: Bool) throws {
        guard loaded.lab.links[name] != nil else {
            throw RuntimeError.io("unknown link '\(name)'")
        }
        let ends = linkEnds[name] ?? []
        guard !ends.isEmpty else {
            throw RuntimeError.io("link '\(name)' is not attached to a running node")
        }
        for end in ends { set(end, up: up) }
        log("link \(name) \(up ? "up" : "down")")
    }

    public func setPort(node: String, iface: String, up: Bool) throws {
        let key = "\(node)/\(iface)"
        guard let binding = ports[key] else {
            throw RuntimeError.io("unknown port \(key)")
        }
        set(binding, up: up)
        log("port \(key) \(up ? "up" : "down")")
    }

    public func setMedia(node: String, index: Int, insert: Bool) async throws {
        let guest = try require(node)
        guard guest.node.disks.indices.contains(index) else {
            throw RuntimeError.io("node '\(node)' has no disk \(index)")
        }
        guard guest.node.disks[index].bus == .usb else {
            throw RuntimeError.io("node '\(node)' disk \(index) is not a USB disk")
        }
        guard let device = guest.usbDisks[index] else {
            throw RuntimeError.io("node '\(node)' disk \(index) is not available to \(insert ? "insert" : "eject")")
        }
        guard let controller = guest.vm.usbControllers.first else {
            throw RuntimeError.io("node '\(node)' has no USB controller")
        }
        if insert {
            try await attach(device, to: controller)
        } else {
            try await detach(device, from: controller)
        }
        log("node '\(node)' disk \(index) \(insert ? "inserted" : "ejected")")
    }

    public func setMemory(node: String, bytes: UInt64) throws {
        let guest = try require(node)
        guard
            let balloon = guest.vm.memoryBalloonDevices.compactMap({ $0 as? VZVirtioTraditionalMemoryBalloonDevice })
                .first
        else {
            throw RuntimeError.io("node '\(node)' has no memory balloon")
        }
        let minimum = VZVirtualMachineConfiguration.minimumAllowedMemorySize
        let maximum = guest.node.memory.bytes
        guard bytes >= minimum, bytes <= maximum, bytes % (1024 * 1024) == 0 else {
            throw RuntimeError.io(
                "memory for '\(node)' must be a multiple of 1MiB between \(ByteSize(bytes: minimum)) and \(guest.node.memory)"
            )
        }
        balloon.targetVirtualMachineMemorySize = bytes
        log("node '\(node)' memory target \(ByteSize(bytes: bytes))")
    }

    public func openDisplay(node: String) throws {
        let guest = try require(node)
        try guest.display.open(node: node, vm: guest.vm, in: displays)
        log("opened display for \(node)")
    }

    public func setUSB(node: String, action: String, device text: String) async throws {
        guard let id = USBDevice(parsing: text) else {
            throw RuntimeError.io("'\(text)' is not a USB id, expected e.g. 0403:6001")
        }
        var guest = try require(node)
        guard let controller = guest.vm.usbControllers.first else {
            throw RuntimeError.io("node '\(node)' has no USB controller. Add a usb device or a USB disk, then restart.")
        }
        switch action {
        case "detach":
            guard let uuid = guest.passthrough[id],
                let device = controller.usbDevices.first(where: { $0.uuid == uuid })
            else {
                throw RuntimeError.io("USB device \(id) is not attached to '\(node)'")
            }
            try await detach(device, from: controller)
            guest.passthrough[id] = nil
            guests[node] = guest
            log("detached \(id) from \(node)")
        case "attach":
            let config = try await USBAccess.configuration(for: id)
            let device = try VZUSBPassthroughDevice(configuration: config)
            try await attach(device, to: controller)
            guest.passthrough[id] = device.uuid
            guests[node] = guest
            log("attached \(id) to \(node)")
        default:
            throw RuntimeError.io("unknown usb action '\(action)'")
        }
    }

    /// Fails, with the console part's hint, when the node has no console.
    public func consoleInfo(node: String) throws -> ControlResult {
        _ = try require(node).console.multiplexer()
        return ControlResult(name: node, nodeNames: guestOrder)
    }

    public func console(for node: String) throws -> ConsoleMultiplexer {
        try require(node).console.multiplexer()
    }

    public func waitUntilStopped() async {
        while isRunning {
            try? await Task.sleep(for: .milliseconds(250))
        }
        forwarder.stop()
        for name in guestOrder {
            guests[name]?.console.close()
        }
    }

    public func perform(_ request: ControlRequest) async throws -> ControlResult {
        switch request.op {
        case "ping":
            return ping()
        case "status":
            return try status(nodes: request.nodes ?? [])
        case "down":
            let seconds = request.timeout ?? 60
            await stop(nodes: request.nodes ?? [], force: request.force ?? false, timeout: .seconds(seconds))
            return try status(nodes: [])
        case "restart":
            try await restart(nodes: request.nodes ?? [])
            return try status(nodes: request.nodes ?? [])
        case "pause":
            try await pause(nodes: request.nodes ?? [])
            return try status(nodes: request.nodes ?? [])
        case "resume":
            try await resume(nodes: request.nodes ?? [])
            return try status(nodes: request.nodes ?? [])
        case "link":
            guard let name = request.link, let up = request.up else {
                throw RuntimeError.io("link needs a name and up or down")
            }
            try setLink(name, up: up)
            return ControlResult(name: name)
        case "port":
            guard let node = request.node, let iface = request.iface, let up = request.up else {
                throw RuntimeError.io("port needs a node, an interface and up or down")
            }
            try setPort(node: node, iface: iface, up: up)
            return ControlResult(name: "\(node)/\(iface)")
        case "media":
            guard let node = request.node, let index = request.index, let insert = request.insert else {
                throw RuntimeError.io("media needs a node, a disk index and eject or insert")
            }
            try await setMedia(node: node, index: index, insert: insert)
            return ControlResult(name: "\(node)/\(index)")
        case "memory":
            guard let node = request.node, let bytes = request.bytes else {
                throw RuntimeError.io("memory needs a node and a size")
            }
            try setMemory(node: node, bytes: bytes)
            return ControlResult(name: node)
        case "display":
            guard let node = request.node else { throw RuntimeError.io("display needs a node") }
            try openDisplay(node: node)
            return ControlResult(name: node)
        case "usb":
            guard let node = request.node, let action = request.action, let device = request.device else {
                throw RuntimeError.io("usb needs a node, attach or detach, and a vendor:product id")
            }
            try await setUSB(node: node, action: action, device: device)
            return ControlResult(name: node)
        case "console", "console-check":
            guard let node = request.node else { throw RuntimeError.io("console needs a node") }
            return try consoleInfo(node: node)
        default:
            throw RuntimeError.io("unknown operation '\(request.op)'")
        }
    }

    // MARK: Internals

    private struct Guest {
        var node: Node
        var vm: VZVirtualMachine
        var console: any ConsolePart
        var display: any DisplayPart
        var usbDisks: [Int: VZUSBMassStorageDevice]
        var passthrough: [USBDevice: UUID]
    }

    private struct PortBinding {
        let nodeName: String
        let interfaceName: String
        let index: Int
        let attachment: VZNetworkDeviceAttachment
    }

    private func require(_ name: String) throws -> Guest {
        guard let guest = guests[name] else {
            throw RuntimeError.io("node '\(name)' is not part of this running lab")
        }
        return guest
    }

    private func resolve(_ names: [String], allowEmpty: Bool) throws -> [String] {
        if names.isEmpty {
            if allowEmpty { return guestOrder }
            throw RuntimeError.io("name at least one node")
        }
        let unknown = names.filter { guests[$0] == nil }
        guard unknown.isEmpty else {
            throw RuntimeError.io("unknown node: \(unknown.joined(separator: ", "))")
        }
        return names
    }

    private func rememberPorts(_ item: BuiltNode) {
        for (index, nic) in item.nics.enumerated() {
            guard let attachment = nic.attachment else { continue }
            let binding = PortBinding(
                nodeName: item.node.name,
                interfaceName: nic.name,
                index: index,
                attachment: attachment
            )
            ports["\(item.node.name)/\(nic.name)"] = binding
            if index < item.node.interfaces.count, case .link(let name) = item.node.interfaces[index].attach {
                linkEnds[name, default: []].append(binding)
            }
        }
    }

    private func set(_ binding: PortBinding, up: Bool) {
        guard let guest = guests[binding.nodeName], binding.index < guest.vm.networkDevices.count else { return }
        guest.vm.networkDevices[binding.index].attachment = up ? binding.attachment : nil
    }

    private func adoptHotUSBDisks(node: String, built: [BuiltUSBDisk]) {
        guard var guest = guests[node], let controller = guest.vm.usbControllers.first else { return }
        for disk in built where disk.cold == nil {
            if let device = controller.usbDevices.first(where: { $0.uuid == disk.uuid }) as? VZUSBMassStorageDevice {
                guest.usbDisks[disk.index] = device
            }
        }
        guests[node] = guest
    }

    private func attach(_ device: any VZUSBDevice, to controller: VZUSBController) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            controller.attach(device: device) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func detach(_ device: any VZUSBDevice, from controller: VZUSBController) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            controller.detach(device: device) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    /// Subnet of a running switch: the one from the lab file, or the one vmnet chose.
    private func subnet(ofSwitch name: String) -> IPv4Subnet? {
        if let subnet = loaded.lab.switches[name]?.ipv4Subnet { return subnet }
        guard let network = networks[name] else { return nil }
        var address = in_addr()
        var mask = in_addr()
        vmnet_network_get_ipv4_subnet(network, &address, &mask)
        let maskValue = UInt32(bigEndian: mask.s_addr)
        guard maskValue != 0 else { return nil }
        return IPv4Subnet(
            address: IPv4Address(UInt32(bigEndian: address.s_addr)),
            prefixLength: maskValue.nonzeroBitCount
        )
    }

    private func reservedIP(node: Node, interface: Interface, mac: MACAddress) -> String? {
        guard case .switch(let name) = interface.attach, let sw = loaded.lab.switches[name] else { return nil }
        return sw.dhcpReservations.first { $0.mac == mac }?.ipv4.description
    }

    private func startForwarding() {
        var rules: [LocalForwarder.Rule] = []
        for (name, _) in networks {
            guard let sw = loaded.lab.switches[name] else { continue }
            for rule in sw.portForwarding where rule.protocol == .tcp {
                let family: Int32 = rule.resolvedFamily == .ipv6 ? AF_INET6 : AF_INET
                guard let host = UInt16(exactly: rule.hostPort), let guest = UInt16(exactly: rule.guestPort) else {
                    continue
                }
                rules.append(LocalForwarder.Rule(hostPort: host, guest: rule.address, guestPort: guest, family: family))
            }
        }
        forwarder.start(rules)
    }

    /// Installs the OS in the background, then starts the VM. `vz up`
    /// returns meanwhile; status shows "installing N%".
    private func beginInstall(_ name: String, vm: VZVirtualMachine, step: any InstallStep, state: NodeStateDirectory) {
        installing[name] = 0
        idleSuppressed += 1
        log("installing \(name): this takes a while; \(Product.name) node ls shows the progress")
        Task { @MainActor [weak self] in
            defer {
                self?.idleSuppressed -= 1
                self?.noteIdle()
            }
            do {
                try await step.install(vm, state: state) { fraction in self?.installing[name] = fraction }
            } catch {
                self?.installing[name] = nil
                self?.installFailed[name] = "install failed"
                self?.log("\(name): install failed: \(error.localizedDescription)")
                return
            }
            self?.installing[name] = nil
            self?.log("installed \(name); starting it")
            do {
                try await step.firstStart(vm, state: state)
            } catch {
                self?.installFailed[name] = "first start failed"
                self?.log(
                    "\(name): first start failed: \(error.localizedDescription). "
                        + "The install is kept: fix the cause and run \(Product.name) up again"
                )
            }
        }
    }

    private func stateLabel(_ guest: Guest) -> String {
        let name = guest.node.name
        if let fraction = installing[name] {
            return "installing \(Int(fraction * 100))%"
        }
        if let failure = installFailed[name], !isAlive(guest.vm.state) {
            return failure
        }
        return label(guest.vm.state)
    }

    private func noteIdle() {
        if idleSuppressed == 0 && !isRunning {
            onIdle?()
        }
    }

    private func isAlive(_ state: VZVirtualMachine.State) -> Bool {
        state != .stopped && state != .error
    }

    private func label(_ state: VZVirtualMachine.State) -> String {
        switch state {
        case .stopped: "stopped"
        case .running: "running"
        case .paused: "paused"
        case .error: "error"
        case .starting: "starting"
        case .pausing: "pausing"
        case .resuming: "resuming"
        case .stopping: "stopping"
        case .saving: "saving"
        case .restoring: "restoring"
        @unknown default: "unknown"
        }
    }

    private func makePlugs(for selected: [Node]) throws -> [String: NICPlug] {
        let lab = loaded.lab
        var plugs: [String: NICPlug] = [:]

        for node in selected {
            for interface in node.interfaces {
                guard case .switch(let name) = interface.attach, networks[name] == nil, let sw = lab.switches[name]
                else { continue }
                log("creating switch \(name) (\(sw.mode.rawValue))")
                networks[name] = try SwitchBuilder.makeNetwork(name: name, sw)
            }
        }

        var used: [String: Int] = [:]
        let selectedNames = Set(selected.map(\.name))
        for node in lab.nodes {
            for interface in node.interfaces {
                let key = "\(node.name)/\(interface.name)"
                switch interface.attach {
                case .switch(let name):
                    if let network = networks[name] { plugs[key] = .network(network) }
                case .link(let name):
                    guard let link = lab.links[name] else { continue }
                    if cables[name] == nil {
                        cables[name] = try LinkBuilder.makeCable(name: name, link)
                    }
                    let cable = cables[name]!
                    let end = used[name, default: 0]
                    used[name] = end + 1
                    if selectedNames.contains(node.name) {
                        plugs[key] = .cable(end == 0 ? cable.ends.0 : cable.ends.1, mtu: cable.mtu)
                    }
                case nil:
                    break
                }
            }
        }
        return plugs
    }
}

/// Forwards VM events to the runner's log. Virtualization calls it on the
/// VM's queue, which is the main queue here.
final class MachineDelegate: NSObject, VZVirtualMachineDelegate, @unchecked Sendable {
    let name: String
    let report: @MainActor @Sendable (String) -> Void

    init(name: String, report: @escaping @MainActor @Sendable (String) -> Void) {
        self.name = name
        self.report = report
    }

    func guestDidStop(_ virtualMachine: VZVirtualMachine) {
        MainActor.assumeIsolated { report("\(name) stopped") }
    }

    func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: any Error) {
        MainActor.assumeIsolated { report("\(name) stopped with error: \(error.localizedDescription)") }
    }

    func virtualMachine(
        _ virtualMachine: VZVirtualMachine,
        networkDevice: VZNetworkDevice,
        attachmentWasDisconnectedWithError error: any Error
    ) {
        MainActor.assumeIsolated { report("\(name): network attachment disconnected: \(error.localizedDescription)") }
    }
}
