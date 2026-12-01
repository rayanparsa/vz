// ImageReference.swift
//
// A name in the image catalog (`vz image ls` / `vz image pull`):
// `debian-13` (a cloud disk), `iso/debian-13` (an installer ISO) or
// `ipsw/macos` (a macOS restore image). The lab file does not use this.
// A node boots the file the pull wrote, listed under `disks` or `macos.restoreImage`.

import Foundation

/// What an image is: a bootable disk, an installer ISO, or a macOS restore image.
public enum ImageKind: String, Sendable, CaseIterable, Codable {
    case disk, iso, ipsw

    /// For messages: "disk", "ISO" or "IPSW".
    public var label: String {
        switch self {
        case .disk: "disk"
        case .iso: "ISO"
        case .ipsw: "IPSW"
        }
    }
}

public struct ImageReference: Sendable, Hashable, CustomStringConvertible {
    public var kind: ImageKind
    public var name: String

    public init(_ kind: ImageKind, _ name: String) {
        self.kind = kind
        self.name = name
    }

    /// "debian-13" (a disk), "disk/debian-13", "iso/debian-13" or "ipsw/macos".
    public init?(parsing text: String) {
        let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let kind: ImageKind
        let name: String
        if parts.count == 2 {
            guard let parsed = ImageKind(rawValue: parts[0]) else { return nil }
            kind = parsed
            name = parts[1]
        } else {
            kind = .disk
            name = parts[0]
        }
        guard let first = name.first, first.isLetter || first.isNumber,
            name.allSatisfy({ $0.isLowercase || $0.isNumber || $0 == "-" || $0 == "." })
        else { return nil }
        self.init(kind, name)
    }

    public var description: String { "\(kind.rawValue)/\(name)" }
}
