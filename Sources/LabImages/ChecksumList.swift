// ChecksumList.swift
//
// Reads the checksum lists distributions publish next to their images.

import Foundation

/// Checksum lists as distributions publish them:
///   GNU      "<hex>  <name>" or "<hex> *<name>"  (sha256sum, Debian, Ubuntu, AlmaLinux)
///   BSD      "SHA256 (<name>) = <hex>"            (Fedora, Rocky; may be PGP signed)
///   one file "<hex>"                              (a <file>.sha512 next to the image)
public enum ChecksumList {
    /// Every file name in the list, in the order listed.
    public static func names(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            if let (name, _) = bsd(line) { return name }
            let fields = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count == 2, hex(fields[0]) != nil else { return nil }
            var listed = fields[1].trimmingCharacters(in: .whitespaces)
            if listed.hasPrefix("*") { listed.removeFirst() }
            return listed
        }
    }

    /// The lowercase hex digest listed for `file`, if any.
    public static func digest(for file: String, in text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        for line in lines where !line.isEmpty && !line.hasPrefix("#") {
            if let (name, hex) = bsd(line) {
                if name == file { return hex }
                continue
            }
            let fields = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count == 2 else { continue }
            var listed = fields[1].trimmingCharacters(in: .whitespaces)
            if listed.hasPrefix("*") { listed.removeFirst() }
            if listed == file { return hex(fields[0]) }
        }
        // A file that holds only one digest describes the file it is named after.
        let words = lines.filter { !$0.isEmpty }
        if words.count == 1, !words[0].contains(" ") {
            return hex(Substring(words[0]))
        }
        return nil
    }

    /// "SHA256 (name) = hex"
    private static func bsd(_ line: String) -> (String, String)? {
        guard let open = line.firstIndex(of: "("), let close = line.range(of: ") = ", options: .backwards),
            open < close.lowerBound
        else { return nil }
        let algorithm = line[..<open].trimmingCharacters(in: .whitespaces)
        guard !algorithm.isEmpty, algorithm.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        let name = String(line[line.index(after: open)..<close.lowerBound])
        guard let digest = hex(line[close.upperBound...]) else { return nil }
        return (name, digest)
    }

    private static func hex(_ text: Substring) -> String? {
        let value = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !value.isEmpty, value.allSatisfy(\.isHexDigit) else { return nil }
        return value
    }
}
