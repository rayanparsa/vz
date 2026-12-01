// HelpScreen.swift
//
// The help screens, drawn in the same style as the rest of the output.
// `vz`, `vz --help` and `vz node` show a menu of commands; a command's own
// help (`vz node stop --help`) reuses ArgumentParser's argument list and
// draws it again. Command names, abstracts and discussions all come from
// the command types, so a new command needs nothing here.

import ArgumentParser
import Foundation
import LabCore

struct HelpScreen {
    /// The command and the names typed to reach it ("node", "stop").
    let command: ParsableCommand.Type
    let path: [String]

    /// The help screen the arguments ask for, if they ask for one: no arguments, a command
    /// group with no subcommand, `-h`, `--help`, or `help <command>`.
    static func requested(_ arguments: [String]) -> HelpScreen? {
        var words = arguments
        var explicit = false
        if words.first == "help" {
            words.removeFirst()
            explicit = true
        }
        if let end = words.firstIndex(of: "--") { words = Array(words[..<end]) }
        if words.contains(where: { $0 == "-h" || $0 == "--help" }) { explicit = true }
        let (command, path, rest) = resolve(words)
        // Hidden commands (internal ones) keep ArgumentParser's behavior.
        if path.isEmpty == false, command.configuration.shouldDisplay == false { return nil }
        if explicit { return HelpScreen(command: command, path: path) }
        let positional = rest.filter { !$0.hasPrefix("-") }
        if isGroup(command), command.configuration.defaultSubcommand == nil, positional.isEmpty {
            // `vz` alone, `vz node`: the menu, not an error. `vz --version` is not help.
            if path.isEmpty && rest.contains("--version") { return nil }
            return HelpScreen(command: command, path: path)
        }
        return nil
    }

    /// Follows subcommand names from the root; stops at the first word that is not one.
    static func resolve(_ words: [String]) -> (ParsableCommand.Type, [String], [String]) {
        var command: ParsableCommand.Type = RootCommand.self
        var path: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            if word.hasPrefix("-") {
                index += 1
                continue
            }
            guard let next = subcommands(of: command).first(where: { names($0).contains(word) }) else { break }
            command = next
            path.append(word)
            index += 1
        }
        let rest = words.enumerated().filter { $0.offset >= index || $0.element.hasPrefix("-") }.map(\.element)
        return (command, path, rest)
    }

    static func subcommands(of command: ParsableCommand.Type) -> [ParsableCommand.Type] {
        command.configuration.subcommands
    }

    static func isGroup(_ command: ParsableCommand.Type) -> Bool {
        !subcommands(of: command).filter { $0.configuration.shouldDisplay }.isEmpty
    }

    static func names(_ command: ParsableCommand.Type) -> [String] {
        [name(command)] + command.configuration.aliases
    }

    static func name(_ command: ParsableCommand.Type) -> String {
        command.configuration.commandName ?? command._commandName
    }

    // MARK: Drawing

    var invocation: String { ([Product.name] + path).joined(separator: " ") }

    func print() {
        if path.isEmpty {
            printRoot()
        } else if Self.isGroup(command) {
            printGroup()
        } else {
            printLeaf()
        }
    }

    private var width: Int { min(Screen.width, 110) }

    /// `vz` and `vz --help`: the main menu.
    private func printRoot() {
        let configuration = command.configuration
        Screen.print(
            Term.indent + Product.name.bold.cyan + "  " + configuration.abstract + "  " + Product.version.dim
        )
        Screen.gap()
        Screen.print(Term.labeled("usage", ["\(Product.name) <command> [options]".cyan], width: 5))
        for group in configuration.groupedSubcommands {
            printCommands(group.name.lowercased(), group.subcommands, defaultCommand: nil)
        }
        let ungrouped = configuration.ungroupedSubcommands.filter { $0.configuration.shouldDisplay }
        if !ungrouped.isEmpty { printCommands("other", ungrouped, defaultCommand: nil) }

        Term.section("options for lab commands")
        printOptions([
            ("-f, --file <path>", "Lab file. Default: lab.yaml"),
            ("--state <path>", "Use another state directory"),
            ("--json", "Machine-readable JSON output"),
            ("-v, --verbose", "More logs. Repeat for debug (-vv)"),
            ("-h, --help", "Show help, for any command"),
        ])

        Term.section("get started")
        Term.printGrid(
            [
                ["\(Product.name) init --example 14".cyan, "copy an example lab into this folder".dim],
                ["\(Product.name) image pull debian-13".cyan, "download the cloud disk it needs".dim],
                ["\(Product.name) up".cyan, "start it".dim],
                ["\(Product.name) node ls".cyan, "see the nodes and their addresses".dim],
            ],
            indent: Term.indent + "  "
        )
        footer()
    }

    /// `vz node`, `vz image pull --help`: the commands of one group.
    private func printGroup() {
        let configuration = command.configuration
        title(configuration.abstract)
        let defaultCommand = configuration.defaultSubcommand
        var usage = "\(invocation) <command> [options]"
        if defaultCommand != nil { usage = "\(invocation) [<command>] [options]" }
        Screen.gap()
        Screen.print(Term.labeled("usage", [usage.cyan], width: 5))
        discussion(configuration.discussion)
        let visible = Self.subcommands(of: command).filter { $0.configuration.shouldDisplay }
        printCommands("commands", visible, defaultCommand: defaultCommand)
        footer()
    }

    /// `vz node stop --help`: arguments and options of one command.
    private func printLeaf() {
        let configuration = command.configuration
        title(configuration.abstract)
        Screen.gap()
        Screen.print(
            Term.labeled("usage", Ansi.wrap(Self.usage(for: command), width: width - 11).map(\.cyan), width: 5)
        )
        discussion(configuration.discussion)

        let sections = Self.argumentSections(for: command)
        let globals = Set([
            "-f, --file <file>", "--state <state>", "--json", "-v, --verbose", "-h, --help", "--version",
        ])
        if let arguments = sections["ARGUMENTS"], !arguments.isEmpty {
            Term.section("arguments")
            printOptions(arguments)
        }
        let options = sections["OPTIONS"] ?? []
        let own = options.filter { !globals.contains($0.name) }
        if !own.isEmpty {
            Term.section("options")
            printOptions(own)
        }
        let shared = options.filter { globals.contains($0.name) && $0.name != "--version" }.map(\.name)
        if !shared.isEmpty {
            Term.section("global options")
            Screen.print(Term.indent + "  " + shared.joined(separator: "   ").dim)
        }
        Screen.gap()
    }

    private func title(_ abstract: String) {
        let head = invocation.bold.cyan
        let lines = Ansi.wrap(abstract, width: width - Ansi.width(invocation) - 6)
        let text = lines.enumerated().map { index, line in
            index == 0
                ? Term.indent + head + "  " + line
                : Term.indent + String(repeating: " ", count: Ansi.width(invocation) + 2) + line
        }
        Screen.print(text.joined(separator: "\n"))
    }

    /// The command list of a menu: name, a › when it has subcommands, the abstract.
    private func printCommands(
        _ heading: String,
        _ commands: [ParsableCommand.Type],
        defaultCommand: ParsableCommand.Type?
    ) {
        Term.section(heading)
        let nameWidth = commands.map { Self.name($0).count + (Self.isGroup($0) ? 2 : 0) }.max() ?? 0
        let column = Term.indent.count + 2 + nameWidth + 3
        for command in commands {
            var name = Self.name(command).cyan
            if Self.isGroup(command) { name += " " + Glyph.info.dim }
            var abstract = command.configuration.abstract
            let aliases = command.configuration.aliases
            if !aliases.isEmpty { abstract += " (also \(aliases.joined(separator: ", ")))" }
            let lines = Ansi.wrap(abstract, width: max(width - column, 30))
            var text = Term.indent + "  " + Ansi.pad(name, nameWidth) + "   " + lines[0]
            if let defaultCommand, ObjectIdentifier(defaultCommand) == ObjectIdentifier(command) {
                text += "  " + "default".dim
            }
            for line in lines.dropFirst() {
                text += "\n" + String(repeating: " ", count: column) + line
            }
            Screen.print(text)
        }
    }

    /// Option names in cyan, their help after them, defaults dim.
    private func printOptions(_ entries: [(name: String, help: String)]) {
        let nameWidth = min(entries.map(\.name.count).max() ?? 0, 28)
        let column = Term.indent.count + 2 + nameWidth + 3
        for entry in entries {
            var help = entry.help
            var defaultValue = ""
            if let range = help.range(of: #"\s*\(default: [^)]*\)$"#, options: .regularExpression) {
                defaultValue = String(help[range]).trimmingCharacters(in: .whitespaces)
                help.removeSubrange(range)
            }
            var lines = Ansi.wrap(help, width: max(width - column, 30))
            if !defaultValue.isEmpty {
                lines[lines.count - 1] += " " + defaultValue.dim
            }
            var text = Term.indent + "  " + Ansi.pad(entry.name.cyan, nameWidth)
            if entry.name.count > nameWidth {
                text += "\n" + String(repeating: " ", count: column) + lines[0]
            } else {
                text += "   " + lines[0]
            }
            for line in lines.dropFirst() {
                text += "\n" + String(repeating: " ", count: column) + line
            }
            Screen.print(text)
        }
    }

    /// The discussion of a command. Example lines (`vz ...  what it does`) get the
    /// command in cyan and the explanation dim; other lines stay as they are.
    private func discussion(_ text: String) {
        guard !text.isEmpty else { return }
        Screen.gap()
        var lines: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(Product.name + " "),
                let gap = trimmed.range(of: #"\s{2,}"#, options: .regularExpression)
            {
                let command = String(trimmed[..<gap.lowerBound])
                let note = String(trimmed[gap.upperBound...])
                lines.append(Term.indent + "  " + command.cyan + String(trimmed[gap]) + note.dim)
            } else if trimmed.hasPrefix(Product.name + " ") {
                lines.append(Term.indent + "  " + trimmed.cyan)
            } else if trimmed.isEmpty {
                lines.append("")
            } else {
                let indent = String(line.prefix { $0 == " " })
                for part in Ansi.wrap(trimmed, width: width - 6 - indent.count) {
                    lines.append(Term.indent + "  " + indent + part)
                }
            }
        }
        Screen.print(lines.joined(separator: "\n"))
    }

    private func footer() {
        Screen.gap()
        let more = path.isEmpty ? "\(Product.name) <command> --help" : "\(invocation) <command> --help"
        Screen.print(Term.indent + more.cyan + "  " + "for the options of a command".dim)
    }

    // MARK: ArgumentParser's text

    /// The usage line without the options every lab command shares.
    static func usage(for command: ParsableCommand.Type) -> String {
        var usage = RootCommand.usageString(for: command)
        for global in ["[--file <file>] ", "[--state <state>] ", "[--json] ", "[--verbose ...] "] {
            usage = usage.replacingOccurrences(of: global, with: "")
        }
        usage = usage.replacingOccurrences(of: " [--file <file>]", with: "")
            .replacingOccurrences(of: " [--state <state>]", with: "")
            .replacingOccurrences(of: " [--json]", with: "")
            .replacingOccurrences(of: " [--verbose ...]", with: "")
        if usage.hasPrefix("USAGE: ") { usage.removeFirst("USAGE: ".count) }
        usage = usage.replacingOccurrences(of: "<subcommand>", with: "<command>")
        return usage
    }

    /// ARGUMENTS and OPTIONS of ArgumentParser's help, as (name, help) pairs.
    static func argumentSections(for command: ParsableCommand.Type) -> [String: [(name: String, help: String)]] {
        let text = RootCommand.helpMessage(for: command, columns: 10_000)
        var sections: [String: [(name: String, help: String)]] = [:]
        var current: String?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if let first = line.first, first != " ", line.hasSuffix(":") || line.contains(": ") {
                let heading = String(line.prefix { $0 != ":" })
                current = heading == heading.uppercased() ? heading : nil
                continue
            }
            guard let section = current, line.hasPrefix("  ") else { continue }
            let body = line.dropFirst(2)
            if body.first == " " {
                // A continuation: the help of a long name goes on the next line.
                let help = body.trimmingCharacters(in: .whitespaces)
                if var entries = sections[section], !entries.isEmpty {
                    let last = entries.removeLast()
                    entries.append((last.name, last.help.isEmpty ? help : last.help + " " + help))
                    sections[section] = entries
                }
                continue
            }
            if let gap = body.range(of: #"\s{2,}"#, options: .regularExpression) {
                sections[section, default: []].append(
                    (String(body[..<gap.lowerBound]), String(body[gap.upperBound...]))
                )
            } else {
                sections[section, default: []].append((String(body).trimmingCharacters(in: .whitespaces), ""))
            }
        }
        return sections
    }
}
