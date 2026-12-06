// ApplePlatform.swift
//
// `platform: apple`: Apple's Mac machine, which runs macOS. It differs from
// the generic machine in every platform part: the Mac platform and boot
// loader, Mac graphics, no serial console, and a one-time install from an
// IPSW restore image before the first boot.
//
// The node lists the IPSW under `disks` like installer media; it is read by
// the installer, never attached. macOS installs onto the first other disk.
// `init` is the same cloud-config file a generic node uses, read here on the
// Mac: the first user becomes the account macOS creates on its first boot,
// and ssh_pwauth turns Remote Login on or off (on by default).

import Foundation
import LabCore
import LabRuntime

import func Yams.load

public struct ApplePlatform: Platform {
    public init() {}

    public var name: String { "apple" }

    /// Apple's macOS license allows two macOS VMs per Mac; Virtualization enforces it.
    public var hostLimit: Int? { 2 }

    /// The Mac machine's files and the install marker: a reset reinstalls macOS.
    public var resetFileNames: Set<String> { NodeStateDirectory.macFileNames }

    static let installTarget = "{ path: macos.asif, size: 80GiB }"

    public func validate(_ node: Node, at path: String, in lab: LoadedLab) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        func error(_ key: String, _ message: String) {
            issues.append(ValidationIssue(.error, "\(path).\(key)", message))
        }
        func warning(_ key: String, _ message: String) {
            issues.append(ValidationIssue(.warning, "\(path).\(key)", message))
        }

        if node.rosetta {
            error("rosetta", "the Rosetta share is for Linux guests; macOS has Rosetta built in")
        }
        if node.nestedVirtualization {
            error("nestedVirtualization", "nested virtualization needs platform: generic")
        }
        if node.secureBoot {
            error("secureBoot", "secureBoot is a UEFI setting; macOS boots with Apple's own secure boot")
        }
        if node.clipboard {
            error("clipboard", "clipboard sharing needs a SPICE agent in the guest, and macOS has none")
        }
        if node.displays.isEmpty {
            error("displays", "macOS needs a display for its installer and login window")
        } else if node.displays.count > 1 {
            // VZMacGraphicsDeviceConfiguration has one display port; Virtualization refuses more at start.
            error("displays", "the Mac machine has one display port: list one display, not \(node.displays.count)")
        }
        if node.consoleLog {
            warning("consoleLog", "macOS writes nothing to \(Product.name)'s serial console")
        }

        let formats = node.disks.map { Self.format(of: $0, in: lab) }
        let installers = formats.indices.filter { formats[$0] == .ipsw }
        if installers.count > 1 {
            error("disks", "list one restore image (.ipsw), not \(installers.count)")
        }
        if let target = formats.indices.first(where: { formats[$0] != .ipsw }) {
            let disk = node.disks[target]
            if disk.overlay || disk.readOnly || formats[target]?.isReadOnlyMedia == true {
                error(
                    "disks[\(target)]",
                    "macOS installs onto the first disk that is not a .ipsw: make it writable, without overlay, for example \(Self.installTarget)"
                )
            }
        } else {
            error(
                "disks",
                "macOS needs a disk to install onto: add a writable disk with a size, for example \(Self.installTarget)"
            )
        }

        if let initPath = node.`init`, !initPath.isEmpty {
            do {
                let firstBoot = try MacFirstBoot.read(Self.userData(initPath, in: lab))
                for note in firstBoot.notes { warning("init", note) }
            } catch let failure {
                issues.append(ValidationIssue(.error, "\(path).init", String(describing: failure)))
            }
        }
        return issues
    }

    public func plan(for node: Node, in lab: LoadedLab) throws -> MachinePlan {
        var account: MacAccount?
        if let initPath = node.`init` {
            do {
                account = try MacFirstBoot.read(Self.userData(initPath, in: lab)).account
            } catch {
                throw RuntimeError.configuration(node: node.name, message: "init: \(error)")
            }
        }
        return MachinePlan(
            firmware: [MacPlatformBoot()],
            console: NoConsole(
                hint: "macOS has no serial console here. Use \(Product.name) node display \(node.name), or SSH"
            ),
            display: Self.display(for: node),
            install: MacOSInstall(restoreImage: Self.installer(of: node, in: lab), account: account)
        )
    }

    @MainActor
    static func display(for node: Node) -> any DisplayPart {
        guard !node.displays.isEmpty else {
            return NoDisplay(
                reason: "the lab file says displays: []; macOS needs a display for its installer and login window"
            )
        }
        return MacGraphicsDisplay(node.displays)
    }

    /// The restore image listed under disks, resolved against the lab file.
    static func installer(of node: Node, in lab: LoadedLab) -> URL? {
        for disk in node.disks where format(of: disk, in: lab) == .ipsw {
            if let file = disk.path ?? disk.storage.flatMap({ lab.lab.storages[$0]?.path }) {
                return lab.resolve(file).standardizedFileURL
            }
        }
        return nil
    }

    static func format(of disk: Disk, in lab: LoadedLab) -> Disk.Format? {
        let file = disk.path ?? disk.storage.flatMap { lab.lab.storages[$0]?.path }
        return file.flatMap(Disk.Format.init(path:))
    }

    /// `init` is a user-data file, or a seed folder that holds one.
    static func userData(_ initPath: String, in lab: LoadedLab) -> URL {
        let url = lab.resolve(initPath)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return url.appendingPathComponent("user-data")
        }
        return url
    }
}

/// What macOS can take from a cloud-config file: one account and Remote Login.
/// Everything else in the file is listed in `notes`, so nothing is ignored silently.
struct MacFirstBoot: Equatable {
    var account: MacAccount?
    var notes: [String] = []

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    static let supportedKeys: Set<String> = ["users", "chpasswd", "ssh_pwauth"]
    static let supportedUserKeys: Set<String> = ["name", "gecos", "plain_text_passwd", "lock_passwd"]
    /// Shorter passwords make Virtualization refuse the first start.
    static let minimumPasswordLength = 4

    static func read(_ url: URL) throws -> MacFirstBoot {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw Failure("cannot read \(url.path)")
        }
        return try parse(text)
    }

    static func parse(_ text: String) throws -> MacFirstBoot {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        guard firstLine.trimmingCharacters(in: .whitespaces) == "#cloud-config" else {
            throw Failure("for platform apple, init must be a #cloud-config file")
        }
        let loaded: Any?
        do {
            loaded = try Yams.load(yaml: text)
        } catch {
            throw Failure("not valid YAML: \(error)")
        }
        guard let root = loaded as? [String: Any] else { return MacFirstBoot() }

        var result = MacFirstBoot()
        let ignored = root.keys.filter { !supportedKeys.contains($0) }.sorted()
        if !ignored.isEmpty {
            result.notes.append(
                "macOS uses only users and ssh_pwauth from init; ignored: \(ignored.joined(separator: ", "))"
            )
        }

        let users = (root["users"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        guard let user = users.first else {
            if root["ssh_pwauth"] != nil {
                result.notes.append("ssh_pwauth needs a user under users; without one, Setup Assistant runs")
            }
            return result
        }
        guard let name = user["name"] as? String, !name.isEmpty else {
            throw Failure("the first user under users needs a name")
        }
        if users.count > 1 {
            result.notes.append("macOS creates only the first user, \(name)")
        }
        let otherKeys = user.keys.filter { !supportedUserKeys.contains($0) }.sorted()
        if !otherKeys.isEmpty {
            result.notes.append("macOS ignores these keys of user \(name): \(otherKeys.joined(separator: ", "))")
        }
        guard let password = user["plain_text_passwd"] as? String ?? chpasswd(root, for: name), !password.isEmpty
        else {
            throw Failure("macOS needs a password for user \(name): set plain_text_passwd")
        }
        guard password.count >= minimumPasswordLength else {
            throw Failure(
                "macOS needs a password of at least \(minimumPasswordLength) characters for user \(name): change plain_text_passwd"
            )
        }
        result.account = MacAccount(
            username: name,
            password: password,
            fullName: user["gecos"] as? String,
            ssh: root["ssh_pwauth"] as? Bool ?? true
        )
        return result
    }

    /// A plain-text password for `name` under chpasswd.users, as Linux lab files set it.
    static func chpasswd(_ root: [String: Any], for name: String) -> String? {
        guard let chpasswd = root["chpasswd"] as? [String: Any], let users = chpasswd["users"] as? [Any] else {
            return nil
        }
        for case let entry as [String: Any] in users where entry["name"] as? String == name {
            let type = entry["type"] as? String ?? "text"
            if type == "text" { return entry["password"] as? String }
        }
        return nil
    }
}
