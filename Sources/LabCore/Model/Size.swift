// Size.swift
//
// Byte sizes with binary units (512MiB, 2GiB).

import Foundation

public struct ByteSize: Sendable, Hashable, Comparable, CustomStringConvertible {
    public let bytes: UInt64

    public init(bytes: UInt64) {
        self.bytes = bytes
    }

    public static func mebibytes(_ value: UInt64) -> ByteSize { ByteSize(bytes: value << 20) }
    public static func gibibytes(_ value: UInt64) -> ByteSize { ByteSize(bytes: value << 30) }

    static let units: [(suffix: String, shift: UInt64)] = [
        ("TiB", 40), ("GiB", 30), ("MiB", 20), ("KiB", 10), ("B", 0),
    ]

    /// Parses "512MiB", "2GiB", "4096B". Returns nil on bad format or overflow.
    public init?(parsing text: String) {
        guard let unit = Self.units.first(where: { text.hasSuffix($0.suffix) }) else { return nil }
        let digits = text.dropLast(unit.suffix.count)
        guard !digits.isEmpty, digits.allSatisfy(\.isASCIIDigit), let value = UInt64(digits) else { return nil }
        let (result, overflow) = value.multipliedReportingOverflow(by: 1 << unit.shift)
        guard !overflow else { return nil }
        self.bytes = result
    }

    /// Largest unit that represents the value exactly.
    public var description: String {
        for unit in Self.units where unit.shift > 0 {
            let factor: UInt64 = 1 << unit.shift
            if bytes >= factor, bytes % factor == 0 {
                return "\(bytes / factor)\(unit.suffix)"
            }
        }
        return "\(bytes)B"
    }

    public static func < (lhs: ByteSize, rhs: ByteSize) -> Bool { lhs.bytes < rhs.bytes }
}

extension ByteSize: Decodable {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let size = ByteSize(parsing: text) else {
            throw invalidValue(decoder, "'\(text)' is not a size; use a number with B, KiB, MiB, GiB or TiB, e.g. 2GiB")
        }
        self = size
    }
}

extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
