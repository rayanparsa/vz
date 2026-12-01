// Lab.swift
//
// Root model of a lab file: name, state, storages, nodes, links, switches.

import Foundation

public struct Lab: Sendable, Equatable {
    /// The lab file format, named after the macOS release it targets (schema/27.json).
    public static let supportedSchemaVersion = 27

    public var schemaVersion: Int
    public var name: String
    /// State directory as written in the file, relative to the lab file.
    /// nil: the default per-lab directory, see StateDirectory.defaultRoot(lab:).
    public var state: String?
    public var storages: [String: Storage]
    public var nodes: [Node]
    public var links: [String: Link]
    public var switches: [String: Switch]

    public init(
        schemaVersion: Int = Lab.supportedSchemaVersion,
        name: String,
        state: String? = nil,
        storages: [String: Storage] = [:],
        nodes: [Node],
        links: [String: Link] = [:],
        switches: [String: Switch] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.name = name
        self.state = state
        self.storages = storages
        self.nodes = nodes
        self.links = links
        self.switches = switches
    }

    public func node(named name: String) -> Node? {
        nodes.first { $0.name == name }
    }
}

extension Lab: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case schemaVersion, name, state, storages, nodes, links, switches
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        name = try c.decode(String.self, forKey: .name)
        state = try c.decodeIfPresent(String.self, forKey: .state)
        storages = try c.decode(.storages, default: [:])
        nodes = try c.decode([Node].self, forKey: .nodes)
        links = try c.decode(.links, default: [:])
        switches = try c.decode(.switches, default: [:])
    }
}

/// A named, reusable disk.
public struct Storage: Sendable, Equatable {
    public var path: String
    /// Used to create the file when it is missing.
    public var size: ByteSize?

    public init(path: String, size: ByteSize? = nil) {
        self.path = path
        self.size = size
    }
}

extension Storage: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable { case path, size }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decode(String.self, forKey: .path)
        size = try c.decodeIfPresent(ByteSize.self, forKey: .size)
    }
}
