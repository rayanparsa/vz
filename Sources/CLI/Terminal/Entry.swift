// Entry.swift
//
// Runs one command line: our help screens, the command, and ArgumentParser's
// errors drawn like every other error. Ends the output frame before exiting.

import ArgumentParser
import Foundation
import LabCore

enum Entry {
    @MainActor
    static func run() async -> Never {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if let help = HelpScreen.requested(arguments) {
            help.print()
            Screen.finish()
            exit(0)
        }
        do {
            var command = try RootCommand.parseAsRoot(arguments)
            if var asyncCommand = command as? AsyncParsableCommand {
                try await asyncCommand.run()
            } else {
                try command.run()
            }
            Screen.finish()
            exit(0)
        } catch {
            let code = report(error, arguments: arguments)
            Screen.finish()
            exit(code)
        }
    }

    /// Prints an error ArgumentParser or a command threw, unless it was printed already.
    static func report(_ error: Error, arguments: [String]) -> Int32 {
        let code = RootCommand.exitCode(for: error)
        if code == .success {
            // --version and other clean exits print their text as it is.
            let text = RootCommand.fullMessage(for: error)
            if !text.isEmpty { print(text) }
            return 0
        }
        // Commands print their own failures and throw ExitCode.
        if error is ExitCode { return code.rawValue }
        let message = RootCommand.message(for: error).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return code.rawValue }

        let full = RootCommand.fullMessage(for: error)
        let lines = full.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let (command, path, rest) = HelpScreen.resolve(arguments)
        var detail: [String] = []
        if lines.contains(where: { $0.hasPrefix("Usage:") }) {
            detail.append("usage  ".dim + HelpScreen.usage(for: command).cyan)
        }
        var next: [String] = []
        if let guess = suggestion(for: rest, in: command) {
            next.append(([Product.name] + path + [guess]).joined(separator: " "))
        }
        if code == .validationFailure || lines.contains(where: { $0.hasPrefix("See '") }) {
            next.append(([Product.name] + path + ["--help"]).joined(separator: " "))
        }
        Term.error(Self.sentence(message))
        if !detail.isEmpty { Screen.print(detail.map { Term.indent + "  " + $0 }.joined(separator: "\n"), to: .err) }
        if !next.isEmpty {
            Screen.gap()
            Screen.print(Term.labeled("try", next.map(Term.command)), to: .err)
        }
        return code.rawValue
    }

    /// "Unexpected argument 'stauts'" becomes "unexpected argument 'stauts'".
    private static func sentence(_ message: String) -> String {
        guard let first = message.first, first.isUppercase else { return message }
        let second = message.dropFirst().first
        // Keep acronyms ("USB ...") as they are.
        if let second, second.isUppercase { return message }
        return first.lowercased() + message.dropFirst()
    }

    /// The closest subcommand to a mistyped one: `vz stauts` suggests `vz status`.
    private static func suggestion(for rest: [String], in command: ParsableCommand.Type) -> String? {
        guard let typed = rest.first(where: { !$0.hasPrefix("-") }) else { return nil }
        let names = HelpScreen.subcommands(of: command).filter { $0.configuration.shouldDisplay }
            .flatMap(HelpScreen.names)
        let scored = names.map { ($0, distance($0, typed)) }.sorted { $0.1 < $1.1 }
        guard let best = scored.first, best.1 <= max(1, typed.count / 3) else { return nil }
        return best.0
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a)
        let b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + [Int](repeating: 0, count: b.count)
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            previous = current
        }
        return previous[b.count]
    }
}
