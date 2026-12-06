// PlatformTests.swift
//
// The platform table and both platforms: validation, the machine plans they
// hand the engine, reset files and host limits. Plans are only inspected, not
// installed, so no VM is created and no entitlement is needed.

import Foundation
import LabCore
import LabRuntime
import Testing

@testable import LabOS

/// Writes a lab with the given nodes (and extra files next to it) and loads it.
func loadLab(_ nodes: String, files: [String: String] = [:]) throws -> LoadedLab {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("lab-platform-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (name, text) in files {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    let file = directory.appendingPathComponent("lab.yaml")
    try "schemaVersion: 27\nname: plan\nnodes:\n\(nodes)\n".write(to: file, atomically: true, encoding: .utf8)
    return try LabLoader.load(file: file.path)
}

func errors(_ issues: [ValidationIssue]) -> [String: String] {
    Dictionary(issues.errors.map { ($0.path, $0.message) }, uniquingKeysWith: { first, _ in first })
}

let macNode = """
      - name: mac
        platform: apple
        cpus: 4
        memory: 8GiB
        init: user-data
        disks: [{ path: images/macos.ipsw }, { path: macos.asif, size: 80GiB }]
    """

let account = """
    #cloud-config
    users:
      - { name: lab, gecos: Lab User, plain_text_passwd: labpass }
    ssh_pwauth: false
    """

@MainActor
@Suite struct PlatformTableTests {
    let table = PlatformTable(StandardPlatforms.all)

    @Test func namesAndLookup() throws {
        #expect(table.names == ["apple", "generic"])
        let lab = try loadLab("  - { name: a, disks: [{ path: a.raw }] }")
        #expect(table.platform(for: lab.lab.nodes[0]) is GenericPlatform)
    }

    @Test func unknownPlatformIsAnError() throws {
        let lab = try loadLab("  - { name: a, platform: windows, disks: [{ path: a.raw }] }")
        #expect(errors(table.validate(lab))["nodes[0].platform"]?.contains("unknown platform 'windows'") == true)
        #expect(throws: RuntimeError.self) { _ = try table.plan(for: lab.lab.nodes[0], in: lab) }
    }

    @Test func hostLimitCountsNodesPerPlatform() throws {
        let three = (1...3).map {
            "  - { name: m\($0), platform: apple, disks: [{ path: m.ipsw }, { path: m\($0).asif, size: 80GiB }] }"
        }
        let lab = try loadLab(three.joined(separator: "\n"))
        #expect(
            errors(table.validate(lab))["nodes"]?.contains("3 apple nodes (m1, m2, m3); one Mac runs at most 2") == true
        )
    }

    @Test func resetFilesComeFromThePlatform() throws {
        let lab = try loadLab("  - { name: a, disks: [{ path: a.raw }] }\n" + macNode, files: ["user-data": account])
        #expect(table.resetFileNames(for: lab.lab.nodes[0]) == ["efi-vars.fd"])
        #expect(table.resetFileNames(for: lab.lab.nodes[1]).contains("macos-installed"))
        #expect(table.resetFileNames(for: lab.lab.nodes[1]).contains("mac-aux-storage"))
    }

    /// A new machine type is one adapter in the table: nothing else changes.
    @Test func aPlatformCanBeAdded() throws {
        struct DisplayOnly: Platform {
            var name: String { "display-only" }
            var resetFileNames: Set<String> { [] }
            func validate(_ node: Node, at path: String, in lab: LoadedLab) -> [ValidationIssue] { [] }
            func plan(for node: Node, in lab: LoadedLab) throws -> MachinePlan {
                GenericUEFI.plan(for: node, console: NoConsole(hint: "display only"))
            }
        }
        let custom = PlatformTable(StandardPlatforms.all + [DisplayOnly()])
        let lab = try loadLab("  - { name: a, platform: display-only, disks: [{ path: a.raw }] }")
        #expect(custom.validate(lab).isEmpty)
        #expect(try custom.plan(for: lab.lab.nodes[0], in: lab).console is NoConsole)
    }
}

@MainActor
@Suite struct GenericPlatformTests {
    let platform = GenericPlatform()

    @Test func serialConsoleSeedAndDisplays() throws {
        let lab = try loadLab("  - { name: a, disks: [{ path: a.raw }], init: user-data, displays: [] }")
        let plan = try platform.plan(for: lab.lab.nodes[0], in: lab)
        #expect(plan.console is VirtioSerialConsole)
        #expect(plan.display is NoDisplay)
        #expect(plan.firmware.contains { $0 is EFIBoot })
        #expect(plan.firmware.contains { $0 is GenericArmPlatform })
        #expect(plan.setup.count == 1 && plan.setup[0] is NoCloudSeed)
        #expect(plan.install == nil)

        let plain = try loadLab("  - { name: a, disks: [{ path: a.raw }] }")
        let plainPlan = try platform.plan(for: plain.lab.nodes[0], in: plain)
        #expect(plainPlan.display is VirtioGraphicsDisplay)
        #expect(plainPlan.setup.isEmpty)
    }

    @Test func restoreImagesNeedTheApplePlatform() throws {
        let lab = try loadLab("  - { name: a, disks: [{ path: a.raw }, { path: m.ipsw }] }")
        let issues = platform.validate(lab.lab.nodes[0], at: "nodes[0]", in: lab)
        #expect(errors(issues)["nodes[0].disks[1]"]?.contains("needs platform: apple") == true)
    }
}

@MainActor
@Suite struct ApplePlatformTests {
    let platform = ApplePlatform()

    @Test func macMachineInstallsFirst() throws {
        let lab = try loadLab(macNode, files: ["user-data": account])
        let node = lab.lab.nodes[0]
        let plan = try platform.plan(for: node, in: lab)
        #expect(plan.firmware.count == 1 && plan.firmware[0] is MacPlatformBoot)
        #expect(plan.display is MacGraphicsDisplay)
        #expect(plan.setup.isEmpty, "init is the account, not a cidata seed disk")
        let console = try #require(plan.console as? NoConsole)
        #expect(console.hint.contains("\(Product.name) node display mac"))

        let install = try #require(plan.install as? MacOSInstall)
        #expect(install.restoreImage == lab.directory.appendingPathComponent("images/macos.ipsw").standardizedFileURL)
        #expect(install.account == MacAccount(username: "lab", password: "labpass", fullName: "Lab User", ssh: false))

        let issues = platform.validate(node, at: "nodes[0]", in: lab)
        #expect(issues.errors.isEmpty, "\(issues)")
        #expect(issues.warnings.isEmpty, "\(issues)")
    }

    @Test func withoutInitSetupAssistantRuns() throws {
        let lab = try loadLab(macNode.replacingOccurrences(of: "    init: user-data\n", with: ""))
        let install = try #require(try platform.plan(for: lab.lab.nodes[0], in: lab).install as? MacOSInstall)
        #expect(install.account == nil)
    }

    @Test func rejectsWhatTheMacMachineCannotUse() throws {
        let lab = try loadLab(
            """
              - name: mac
                platform: apple
                rosetta: true
                nestedVirtualization: true
                secureBoot: true
                clipboard: true
                consoleLog: true
                displays: []
                disks: [{ path: m.ipsw }, { path: base.raw, overlay: true }]
            """
        )
        let issues = platform.validate(lab.lab.nodes[0], at: "nodes[0]", in: lab)
        #expect(
            Set(issues.errors.map(\.path)) == [
                "nodes[0].rosetta", "nodes[0].nestedVirtualization", "nodes[0].secureBoot",
                "nodes[0].clipboard", "nodes[0].displays", "nodes[0].disks[1]",
            ]
        )
        #expect(issues.warnings.contains { $0.path == "nodes[0].consoleLog" })
    }

    /// Virtualization refuses to start a Mac machine with more displays than its one display port.
    @Test func oneDisplayOnly() throws {
        let lab = try loadLab(
            """
              - name: mac
                platform: apple
                displays: [{ width: 1920, height: 1080 }, { width: 1280, height: 800 }]
                disks: [{ path: m.ipsw }, { path: macos.asif, size: 80GiB }]
            """
        )
        let issues = platform.validate(lab.lab.nodes[0], at: "nodes[0]", in: lab)
        #expect(errors(issues)["nodes[0].displays"]?.contains("one display port") == true)
    }

    @Test func needsOneInstallerAndADiskToInstallOnto() throws {
        let noTarget = try loadLab("  - { name: mac, platform: apple, disks: [{ path: m.ipsw }] }")
        #expect(
            errors(platform.validate(noTarget.lab.nodes[0], at: "nodes[0]", in: noTarget))["nodes[0].disks"]?
                .contains("needs a disk to install onto") == true
        )
        let two = try loadLab(
            "  - { name: mac, platform: apple, disks: [{ path: a.ipsw }, { path: b.ipsw }, { path: m.asif, size: 80GiB }] }"
        )
        #expect(
            errors(platform.validate(two.lab.nodes[0], at: "nodes[0]", in: two))["nodes[0].disks"]?
                .contains("list one restore image") == true
        )
    }

    @Test func initMustBeCloudConfig() throws {
        let lab = try loadLab(macNode, files: ["user-data": "users: []\n"])
        let issues = platform.validate(lab.lab.nodes[0], at: "nodes[0]", in: lab)
        #expect(errors(issues)["nodes[0].init"]?.contains("#cloud-config") == true)
        #expect(throws: RuntimeError.self) { _ = try platform.plan(for: lab.lab.nodes[0], in: lab) }
    }
}

@Suite struct MacFirstBootTests {
    @Test func accountFromUsersAndChpasswd() throws {
        let linuxStyle = try MacFirstBoot.parse(
            """
            #cloud-config
            users:
              - { name: lab, shell: /bin/bash, lock_passwd: false }
            chpasswd:
              users:
                - { name: lab, password: secret, type: text }
            packages: [htop]
            """
        )
        #expect(linuxStyle.account == MacAccount(username: "lab", password: "secret", ssh: true))
        #expect(linuxStyle.notes.contains { $0.contains("ignored: packages") })
        #expect(linuxStyle.notes.contains { $0.contains("ignores these keys of user lab: shell") })
    }

    @Test func passwordIsRequired() {
        #expect(throws: MacFirstBoot.Failure.self) {
            _ = try MacFirstBoot.parse("#cloud-config\nusers:\n  - { name: lab }\n")
        }
    }

    /// Virtualization refuses the first start with a shorter password.
    @Test func passwordNeedsFourCharacters() throws {
        #expect(throws: MacFirstBoot.Failure.self) {
            _ = try MacFirstBoot.parse("#cloud-config\nusers:\n  - { name: lab, plain_text_passwd: lab }\n")
        }
        #expect(
            try MacFirstBoot.parse("#cloud-config\nusers:\n  - { name: lab, plain_text_passwd: labs }\n").account != nil
        )
    }

    @Test func onlyTheFirstUserIsCreated() throws {
        let result = try MacFirstBoot.parse(
            """
            #cloud-config
            users:
              - default
              - { name: a, plain_text_passwd: apass }
              - { name: b, plain_text_passwd: bpass }
            """
        )
        #expect(result.account?.username == "a")
        #expect(result.notes.contains { $0.contains("only the first user, a") })
    }

    @Test func emptyFileMeansSetupAssistant() throws {
        #expect(try MacFirstBoot.parse("#cloud-config\n").account == nil)
    }
}
