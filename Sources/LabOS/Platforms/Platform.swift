// Platform.swift
//
// A platform is one machine type Virtualization can run: the generic Arm
// machine with UEFI, or Apple's Mac machine. A node picks one with
// `platform:` (default: generic). Everything that differs between machine
// types lives in that platform's adapter: what it can use, the machine plan,
// an install step, the files `vz node reset` deletes, and host limits.
//
// The rest of vz looks a node's platform up in PlatformTable and calls
// it. No other code asks which platform or operating system a node runs, so
// a new machine type is one new adapter and one line in StandardPlatforms.

import Foundation
import LabCore
import LabRuntime

public protocol Platform: Sendable {
    /// The value of `platform:` in the lab file, for example "generic".
    var name: String { get }
    /// How many nodes of this platform one Mac runs at a time, if limited.
    var hostLimit: Int? { get }
    /// Names in a node's state directory that `vz node reset` deletes,
    /// besides disk layers and the seed, which every platform has.
    var resetFileNames: Set<String> { get }

    /// What the lab file asks for that this platform cannot do. `path` is the
    /// node's place in the file, for example "nodes[2]".
    func validate(_ node: Node, at path: String, in lab: LoadedLab) -> [ValidationIssue]

    /// The platform half of the machine: firmware, console, display, first-boot
    /// setup and an install step. The lab file's hardware is added by the engine.
    @MainActor func plan(for node: Node, in lab: LoadedLab) throws -> MachinePlan
}

extension Platform {
    public var hostLimit: Int? { nil }
}

/// The platforms vz ships.
public enum StandardPlatforms {
    public static let all: [any Platform] = [GenericPlatform(), ApplePlatform()]
}

/// Looks a node's platform up by name. It is also the MachinePlanner the CLI
/// gives the engine.
public struct PlatformTable: Sendable {
    public let platforms: [String: any Platform]

    public init(_ list: [any Platform]) {
        var platforms: [String: any Platform] = [:]
        for platform in list {
            precondition(platforms[platform.name] == nil, "two platforms named \(platform.name)")
            platforms[platform.name] = platform
        }
        self.platforms = platforms
    }

    /// Known names, sorted, for messages.
    public var names: [String] { platforms.keys.sorted() }

    public func platform(for node: Node) -> (any Platform)? {
        platforms[node.platform]
    }

    /// Each node's platform rules, unknown platform names, and host limits.
    public func validate(_ lab: LoadedLab) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        var counts: [String: [String]] = [:]
        for (index, node) in lab.lab.nodes.enumerated() {
            let path = "nodes[\(index)]"
            guard let platform = platform(for: node) else {
                issues.append(
                    ValidationIssue(
                        .error,
                        "\(path).platform",
                        "unknown platform '\(node.platform)'; use \(names.joined(separator: " or "))"
                    )
                )
                continue
            }
            counts[platform.name, default: []].append(node.name)
            issues += platform.validate(node, at: path, in: lab)
        }
        for name in counts.keys.sorted() {
            let nodes = counts[name]!
            if let limit = platforms[name]?.hostLimit, nodes.count > limit {
                issues.append(
                    ValidationIssue(
                        .error,
                        "nodes",
                        "\(nodes.count) \(name) nodes (\(nodes.joined(separator: ", "))); one Mac runs at most \(limit) at a time"
                    )
                )
            }
        }
        return issues
    }

    /// Reset file names of a node's platform. An unknown platform resets only
    /// what every node has.
    public func resetFileNames(for node: Node) -> Set<String> {
        platform(for: node)?.resetFileNames ?? []
    }
}

extension PlatformTable: MachinePlanner {
    public func plan(for node: Node, in lab: LoadedLab) throws -> MachinePlan {
        guard let platform = platform(for: node) else {
            throw RuntimeError.configuration(
                node: node.name,
                message: "unknown platform '\(node.platform)'; use \(names.joined(separator: " or "))"
            )
        }
        return try platform.plan(for: node, in: lab)
    }
}
