// ConsoleReplay.swift
//
// A console attach replays recent guest output so the login prompt is
// visible. That output can contain requests that make the terminal answer:
// agetty measures a serial console with "ESC [6n" (cursor position) each time
// it starts, before printing the login prompt.
// Replayed later, the user's terminal answers again and the answer reaches the
// guest as typed input, for example "^[[82;290R" at the login prompt.
//
// The replay is for display only, so every sequence that asks the terminal
// for a reply is removed from it. Live output is not filtered: when the guest
// asks while someone is attached, it is waiting for that answer.

import Foundation

public enum ConsoleReplay {
    static let escape: UInt8 = 0x1B
    static let bell: UInt8 = 0x07
    static let enquiry: UInt8 = 0x05

    /// `data` without terminal queries. An escape sequence cut off at the end
    /// is dropped too, since it may be the start of a query.
    public static func removingQueries(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        var out = [UInt8]()
        out.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == enquiry {  // ENQ: answerback
                index += 1
                continue
            }
            guard byte == escape else {
                out.append(byte)
                index += 1
                continue
            }
            guard index + 1 < bytes.count else { break }
            switch bytes[index + 1] {
            case UInt8(ascii: "["):
                guard let end = csiEnd(bytes, from: index + 2) else { return Data(out) }
                if !isCSIQuery(bytes[(index + 2)...end]) {
                    out.append(contentsOf: bytes[index...end])
                }
                index = end + 1
            case UInt8(ascii: "]"):
                guard let (end, bodyEnd) = stringEnd(bytes, from: index + 2) else { return Data(out) }
                if !isOSCQuery(bytes[(index + 2)..<bodyEnd]) {
                    out.append(contentsOf: bytes[index...end])
                }
                index = end + 1
            case UInt8(ascii: "P"):
                // DCS: in a console replay these are requests (DECRQSS, XTGETTCAP).
                guard let (end, _) = stringEnd(bytes, from: index + 2) else { return Data(out) }
                index = end + 1
            case UInt8(ascii: "Z"):
                // DECID: identify terminal.
                index += 2
            default:
                out.append(byte)
                index += 1
            }
        }
        return Data(out)
    }

    /// Index of the final byte of a CSI sequence whose parameters start at `start`.
    static func csiEnd(_ bytes: [UInt8], from start: Int) -> Int? {
        var index = start
        while index < bytes.count {
            if (0x40...0x7E).contains(bytes[index]) { return index }
            guard (0x20...0x3F).contains(bytes[index]) else { return index }
            index += 1
        }
        return nil
    }

    /// Requests: DSR / CPR (n), device attributes (c), window reports (t),
    /// mode requests (DECRQM, "$p"), and the keyboard protocol query ("?u").
    static func isCSIQuery(_ sequence: ArraySlice<UInt8>) -> Bool {
        guard let final = sequence.last else { return false }
        let body = sequence.dropLast()
        switch final {
        case UInt8(ascii: "n"), UInt8(ascii: "c"):
            return true
        case UInt8(ascii: "t"):
            // Only the report requests (11, 13, 14, 15, 16, 18, 19, 20, 21);
            // resizing or moving the window in a replay is also unwanted, so drop all.
            return true
        case UInt8(ascii: "p"):
            return body.contains(UInt8(ascii: "$"))
        case UInt8(ascii: "u"):
            return body.first == UInt8(ascii: "?")
        default:
            return false
        }
    }

    /// OSC queries put "?" where a value would go, for example "11;?" (background color).
    static func isOSCQuery(_ body: ArraySlice<UInt8>) -> Bool {
        body.split(separator: UInt8(ascii: ";")).dropFirst().contains { $0.elementsEqual([UInt8(ascii: "?")]) }
    }

    /// End of an OSC or DCS string: BEL, or ST (ESC \). Returns the index of
    /// the last terminator byte and the index where the body ends.
    static func stringEnd(_ bytes: [UInt8], from start: Int) -> (end: Int, bodyEnd: Int)? {
        var index = start
        while index < bytes.count {
            if bytes[index] == bell { return (index, index) }
            if bytes[index] == escape {
                guard index + 1 < bytes.count else { return nil }
                if bytes[index + 1] == UInt8(ascii: "\\") { return (index + 1, index) }
            }
            index += 1
        }
        return nil
    }
}
