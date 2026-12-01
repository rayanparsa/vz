// Screen.swift
//
// Where human output goes and how it is colored. Commands build styled
// strings (`"up".green`) and print them through `Screen`, which removes the
// escape codes when the stream is not a color terminal: a pipe, a file,
// NO_COLOR set or TERM=dumb. FORCE_COLOR turns colors on anyway.
//
// On a terminal the output is framed by one blank line before and after,
// so it stands apart from the shell prompt. Pipes get no frame.

import Foundation
import Synchronization

enum TermStream: Sendable {
    case out, err

    var descriptor: Int32 { self == .out ? STDOUT_FILENO : STDERR_FILENO }
    var isTerminal: Bool { isatty(descriptor) == 1 }

    var colors: Bool { self == .out ? Screen.colorsOut : Screen.colorsErr }
}

enum Screen {
    private struct State {
        /// Something was written since the program started.
        var started = false
        /// The last line written was empty, so no gap is needed before the next block.
        var atBlank = true
        /// A blank line goes before the next line.
        var gapPending = false
        var lastStream: TermStream = .out
    }

    private static let state = Mutex(State())

    static let colorsOut = colors(for: .out)
    static let colorsErr = colors(for: .err)

    private static func colors(for stream: TermStream) -> Bool {
        let environment = ProcessInfo.processInfo.environment
        if let value = environment["NO_COLOR"], !value.isEmpty { return false }
        if let value = environment["FORCE_COLOR"], !value.isEmpty, value != "0" { return true }
        if environment["TERM"] == "dumb" { return false }
        return stream.isTerminal
    }

    /// Columns of the terminal; 100 when stdout is not one.
    static var width: Int {
        var size = winsize()
        if ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0, size.ws_col > 0 { return Int(size.ws_col) }
        if let columns = ProcessInfo.processInfo.environment["COLUMNS"].flatMap(Int.init), columns > 0 {
            return columns
        }
        return 100
    }

    /// Prints one or more lines. Embedded newlines are fine.
    static func print(_ text: String, to stream: TermStream = .out) {
        state.withLock { state in
            var output = prefix(&state, stream)
            output += text + "\n"
            state.atBlank = text.isEmpty || text.hasSuffix("\n")
            state.lastStream = stream
            write(output, to: stream)
        }
    }

    /// The next printed line starts a new block: one blank line before it.
    static func gap() {
        state.withLock { state in
            if !state.atBlank { state.gapPending = true }
        }
    }

    /// Writes text as it is, after the pending blank line. For live redraws and prompts.
    static func raw(_ text: String, to stream: TermStream = .out, endsLine: Bool = false) {
        state.withLock { state in
            let output = prefix(&state, stream) + text
            if endsLine { state.atBlank = false }
            state.lastStream = stream
            write(output, to: stream)
        }
    }

    /// Ends the frame: one blank line after the output, on a terminal.
    static func finish() {
        state.withLock { state in
            guard state.started, !state.atBlank, state.lastStream.isTerminal else { return }
            write("\n", to: state.lastStream)
            state.atBlank = true
        }
    }

    /// The blank line that opens the frame or separates blocks.
    private static func prefix(_ state: inout State, _ stream: TermStream) -> String {
        defer {
            state.started = true
            state.gapPending = false
        }
        if !state.started { return stream.isTerminal ? "\n" : "" }
        return state.gapPending && !state.atBlank ? "\n" : ""
    }

    private static func write(_ text: String, to stream: TermStream) {
        let plain = stream.colors ? text : Ansi.strip(text)
        let handle = stream == .out ? FileHandle.standardOutput : FileHandle.standardError
        try? handle.write(contentsOf: Data(plain.utf8))
    }
}

/// Escape codes and the width they take on screen.
enum Ansi {
    static let escape = "\u{1B}["

    static func wrap(_ text: String, _ on: String, _ off: String) -> String {
        text.isEmpty ? text : escape + on + "m" + text + escape + off + "m"
    }

    /// The text without escape codes.
    static func strip(_ text: String) -> String {
        guard text.contains("\u{1B}") else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        var iterator = text.unicodeScalars.makeIterator()
        while let scalar = iterator.next() {
            guard scalar == "\u{1B}" else {
                result.unicodeScalars.append(scalar)
                continue
            }
            guard let kind = iterator.next() else { break }
            if kind == "]" {
                // OSC (hyperlinks): ends with BEL or ESC \.
                while let next = iterator.next() {
                    if next == "\u{07}" { break }
                    if next == "\u{1B}" {
                        _ = iterator.next()
                        break
                    }
                }
            } else {
                // CSI: ESC [ parameters final-letter.
                while let next = iterator.next() {
                    if next.properties.isAlphabetic { break }
                }
            }
        }
        return result
    }

    /// Columns the text takes: escape codes take none.
    static func width(_ text: String) -> Int {
        strip(text).count
    }

    /// Pads with spaces to `width` columns.
    static func pad(_ text: String, _ width: Int) -> String {
        let missing = width - self.width(text)
        return missing > 0 ? text + String(repeating: " ", count: missing) : text
    }

    /// Pads on the left, for numbers.
    static func padLeft(_ text: String, _ width: Int) -> String {
        let missing = width - self.width(text)
        return missing > 0 ? String(repeating: " ", count: missing) + text : text
    }

    /// Cuts the text to `width` columns, ending with an ellipsis. Keeps escape codes intact.
    static func truncate(_ text: String, _ width: Int) -> String {
        guard width > 0, self.width(text) > width else { return text }
        var result = ""
        var visible = 0
        var escape: [Character] = []
        for character in text {
            if !escape.isEmpty {
                escape.append(character)
                // CSI ends with a letter, OSC with BEL or ESC \.
                let done =
                    escape[1] == "]"
                    ? character == "\u{07}" || (character == "\\" && escape.dropLast().last == "\u{1B}")
                    : escape.count > 2 && character.isLetter
                if done {
                    result.append(contentsOf: escape)
                    escape = []
                }
                continue
            }
            if character == "\u{1B}" {
                escape = [character]
                continue
            }
            if visible == width - 1 { break }
            result.append(character)
            visible += 1
        }
        // Close any color and any hyperlink the cut left open.
        return result + "…" + Self.escape + "0m" + "\u{1B}]8;;\u{1B}\\"
    }

    /// Splits text into lines of at most `width` columns, at spaces.
    static func wrap(_ text: String, width: Int) -> [String] {
        guard width > 10 else { return [text] }
        var lines: [String] = []
        var current = ""
        for word in text.split(separator: " ", omittingEmptySubsequences: false) {
            let word = String(word)
            if current.isEmpty {
                current = word
            } else if self.width(current) + 1 + self.width(word) <= width {
                current += " " + word
            } else {
                lines.append(current)
                current = word
            }
        }
        lines.append(current)
        return lines
    }
}

extension String {
    /// A clickable link in terminals that support OSC 8; plain text in the others.
    func link(_ url: URL) -> String {
        "\u{1B}]8;;\(url.absoluteString)\u{1B}\\" + self + "\u{1B}]8;;\u{1B}\\"
    }

    var bold: String { Ansi.wrap(self, "1", "22") }
    var dim: String { Ansi.wrap(self, "2", "22") }
    var italic: String { Ansi.wrap(self, "3", "23") }
    var underline: String { Ansi.wrap(self, "4", "24") }
    var red: String { Ansi.wrap(self, "31", "39") }
    var green: String { Ansi.wrap(self, "32", "39") }
    var yellow: String { Ansi.wrap(self, "33", "39") }
    var blue: String { Ansi.wrap(self, "34", "39") }
    var magenta: String { Ansi.wrap(self, "35", "39") }
    var cyan: String { Ansi.wrap(self, "36", "39") }
}

/// The few symbols the output uses, in one place.
enum Glyph {
    static let ok = "✓"
    static let fail = "✗"
    static let warn = "!"
    static let info = "›"
    static let ask = "?"
    static let dot = "●"
    static let half = "◐"
    static let hollow = "○"
    static let pending = "·"
    static let up = "▲"
    static let down = "▼"
    static let branch = "├─"
    static let last = "└─"
    static let separator = "·"
    static let both = "↔"
    static let spinner = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]
}
