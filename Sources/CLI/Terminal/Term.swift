// Term.swift
//
// The visual language of human output, so every command looks the same:
//
//   ✓ green    done          ✗ red      failed (stderr)
//   ! yellow   warning       › blue     information
//   ● state    a node or lab, colored by its state
//   next       the commands to run after this one, in cyan
//
// Every line is indented two spaces. Secondary text is dim. `--json` never
// comes through here.

import ArgumentParser
import Foundation
import LabCore

enum Term {
    static let indent = "  "

    // MARK: Messages

    /// `✓ title`, dim detail lines under it, then the next commands.
    static func success(_ title: String, detail: [String] = [], next: [String] = []) {
        message(Glyph.ok.green, title, detail: detail, to: .out)
        self.next(next)
    }

    static func info(_ title: String, detail: [String] = [], next: [String] = []) {
        message(Glyph.info.blue, title, detail: detail, to: .out)
        self.next(next)
    }

    /// On stderr, so it never mixes into output a script reads.
    static func warning(_ title: String, detail: [String] = []) {
        message(Glyph.warn.yellow.bold, title, detail: detail, to: .err)
    }

    static func warnings(_ lines: [String]) {
        for line in lines { warning(line) }
    }

    /// On stderr. A multi-line message shows its first line as the title.
    static func error(_ message: String, detail: [String] = [], next: [String] = []) {
        var lines = message.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let first = lines.isEmpty ? message : lines.removeFirst()
        let (title, hints) = splitHint(first)
        self.message(Glyph.fail.red.bold, title, detail: lines + detail, to: .err)
        let commands = next + hints.filter { !next.contains($0) }
        guard !commands.isEmpty else { return }
        Screen.gap()
        Screen.print(labeled("try", commands.map(command)), to: .err)
    }

    /// Messages end with what to do: "lab 'x' is not running. Start it with vz up."
    /// The commands of that last sentence go to the `try` block instead.
    static func splitHint(_ message: String) -> (title: String, commands: [String]) {
        let verbs = ["Start", "Stop", "Run", "Try", "Use", "See"]
        guard let range = message.range(of: ". ", options: .backwards) else { return (message, []) }
        let last = String(message[range.upperBound...])
        guard verbs.contains(where: { last.hasPrefix($0 + " ") }) else { return (message, []) }
        let stops: Set<String> = ["and", "or", "to", "before", "then", "first", "for", "if", "in"]
        var commands: [String] = []
        var current: [String]?
        for raw in last.split(separator: " ").map(String.init) {
            var word = raw
            var ends = false
            while let end = word.last, ".,;:)".contains(end) {
                word.removeLast()
                ends = true
            }
            if word == Product.name {
                if let current, current.count > 1 { commands.append(current.joined(separator: " ")) }
                current = [word]
            } else if current != nil, !stops.contains(word) {
                current?.append(word)
            } else if current != nil {
                if let current, current.count > 1 { commands.append(current.joined(separator: " ")) }
                current = nil
            }
            if ends, let finished = current {
                if finished.count > 1 { commands.append(finished.joined(separator: " ")) }
                current = nil
            }
        }
        if let current, current.count > 1 { commands.append(current.joined(separator: " ")) }
        guard !commands.isEmpty else { return (message, []) }
        return (String(message[..<range.lowerBound]), commands)
    }

    /// Long titles and details wrap at the terminal width, aligned under the text.
    private static func message(_ glyph: String, _ title: String, detail: [String], to stream: TermStream) {
        Screen.gap()
        let hang = indent + "  "
        let width = max(Screen.width - hang.count - 1, 40)
        var lines: [String] = []
        for (index, line) in Ansi.wrap(title, width: width).enumerated() {
            lines.append((index == 0 ? indent + glyph + " " : hang) + line)
        }
        for line in detail {
            lines += Ansi.wrap(line, width: width).map { hang + $0.dim }
        }
        Screen.print(lines.joined(separator: "\n"), to: stream)
    }

    // MARK: Blocks

    /// The commands worth running next, in their own block:
    ///
    ///     next  vz node console vm1
    ///           vz down
    static func next(_ commands: [String]) {
        nextBlock(commands, to: .out)
    }

    private static func nextBlock(_ commands: [String], to stream: TermStream) {
        guard !commands.isEmpty else { return }
        Screen.gap()
        Screen.print(labeled("next", commands.map(command)), to: stream)
    }

    /// A dim label in front of the first line, the other lines aligned under it.
    static func labeled(_ label: String, _ lines: [String], width: Int = 4) -> String {
        let column = max(width, label.count) + 2
        return lines.enumerated().map { index, line in
            let head = index == 0 ? Ansi.pad(label.dim, column) : String(repeating: " ", count: column)
            return indent + head + line
        }.joined(separator: "\n")
    }

    /// A command in cyan; anything else (a sentence) as it is.
    static func command(_ text: String) -> String {
        text.hasPrefix(Product.name + " ") ? text.cyan : text
    }

    /// The bold title of a report with its context after it:
    ///
    ///     ospf-triangle  ·  ~/labs/ospf/lab.yaml
    static func header(_ title: String, _ context: [String] = []) {
        Screen.gap()
        let parts = [title.bold] + context.filter { !$0.isEmpty }.map(\.dim)
        Screen.print(indent + parts.joined(separator: "  \(Glyph.separator.dim)  "))
    }

    /// A section heading inside a report.
    static func section(_ title: String) {
        Screen.gap()
        Screen.print(indent + title.bold)
    }

    static func line(_ text: String = "", to stream: TermStream = .out) {
        Screen.print(text.isEmpty ? "" : indent + text, to: stream)
    }

    static func gap() { Screen.gap() }

    /// A dim summary line closing a report: "3 labs · 1 running · 2 stopped".
    static func summary(_ parts: [String]) {
        Screen.gap()
        Screen.print(indent + parts.joined(separator: "  \(Glyph.separator)  ").dim)
    }

    // MARK: Layout

    enum Align { case left, right }

    /// Rows with aligned columns. Widths ignore escape codes, the last column is not
    /// padded and, on a terminal, lines are cut to the screen width.
    static func grid(_ rows: [[String]], indent: String = Term.indent, align: [Align] = [], spacing: Int = 2)
        -> [String]
    {
        let columns = rows.map(\.count).max() ?? 0
        var widths = [Int](repeating: 0, count: columns)
        for row in rows {
            for (index, cell) in row.enumerated() {
                widths[index] = max(widths[index], Ansi.width(cell))
            }
        }
        let gap = String(repeating: " ", count: spacing)
        let limit = TermStream.out.isTerminal ? Screen.width - 1 : Int.max
        return rows.map { row in
            var cells: [String] = []
            // A column empty in every row takes no space.
            for (index, cell) in row.enumerated() where widths[index] > 0 {
                let last = index == row.count - 1
                let alignment = index < align.count ? align[index] : .left
                if alignment == .right {
                    cells.append(Ansi.padLeft(cell, widths[index]))
                } else {
                    cells.append(last ? cell : Ansi.pad(cell, widths[index]))
                }
            }
            // Columns empty in this row leave trailing spaces behind.
            var line = indent + cells.joined(separator: gap)
            while line.hasSuffix(" ") { line.removeLast() }
            return Ansi.truncate(line, limit)
        }
    }

    static func printGrid(_ rows: [[String]], indent: String = Term.indent, align: [Align] = []) {
        guard !rows.isEmpty else { return }
        Screen.print(grid(rows, indent: indent, align: align).joined(separator: "\n"))
    }

    /// The tree branch for item `index` of `count`: ├─ or └─, dim.
    static func branch(_ index: Int, of count: Int) -> String {
        (index == count - 1 ? Glyph.last : Glyph.branch).dim
    }

    // MARK: States

    /// The dot and the word for a node or lab state, both colored.
    static func state(_ state: String) -> (dot: String, word: String) {
        switch state {
        case "running":
            return (Glyph.dot.green, state.green)
        case "paused":
            return (Glyph.dot.yellow, state.yellow)
        case "starting", "stopping", "restarting":
            return (Glyph.half.yellow, state.yellow)
        case "stopped":
            return (Glyph.hollow.dim, state.dim)
        case "error", "install failed", "first start failed":
            return (Glyph.dot.red, state.red)
        default:
            if state.hasPrefix("installing") { return (Glyph.half.cyan, state.cyan) }
            if state.contains("fail") || state.contains("error") { return (Glyph.dot.red, state.red) }
            return (Glyph.dot.blue, state)
        }
    }

    /// A URL with its host in bold and the rest dim, clickable where the terminal allows,
    /// so the publisher stands out: **cloud.debian.org**/images/cloud/trixie/latest/x.tar.xz
    static func url(_ url: URL) -> String {
        guard let host = url.host() else { return url.absoluteString.link(url) }
        var rest = url.path()
        if let query = url.query() { rest += "?" + query }
        return (host.bold + rest.dim).link(url)
    }

    /// A plug state: ▲ up in green, ▼ down in red.
    static func plug(_ connected: Bool) -> String {
        connected ? "\(Glyph.up) up".green : "\(Glyph.down) down".red
    }

    // MARK: Paths and failures

    /// Home-relative when it fits. Otherwise the parent directory and the file name.
    static func displayPath(_ path: String, limit: Int = 52) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let text = path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
        guard text.count > limit else { return String(text) }
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent().lastPathComponent
        let tail = url.lastPathComponent
        return parent.isEmpty ? tail : ".../\(parent)/\(tail)"
    }

    /// Prints the message and returns an error ArgumentParser will not also print.
    static func failure(_ message: String, detail: [String] = [], json: Bool = false) -> Error {
        if json {
            let text = ([message] + detail).joined(separator: "\n")
            try? Output.json(FailureReport(error: text))
            return ExitCode.failure
        }
        error(message, detail: detail)
        return ExitCode.failure
    }

    /// Asks a yes or no question on the terminal. Default: no.
    static func ask(_ question: String) -> Bool {
        Screen.gap()
        Screen.raw(indent + Glyph.ask.yellow.bold + " " + question.bold + " " + "[y/N]".dim + " ", to: .err)
        let answer = readLine()?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        Screen.raw("", to: .err, endsLine: true)
        return answer == "y" || answer == "yes"
    }
}
