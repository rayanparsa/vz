import ArgumentParser
import Foundation
import LabCore
import LabRuntime

/// Printing helpers shared by commands.
enum Output {
    /// Prints issues, errors first, each with its place in the file:
    ///
    ///     ✗ nodes[2].interfaces[1].attach
    ///       switch 'wan' is not defined. Add it under switches.
    static func issues(_ issues: [ValidationIssue], file: String) {
        let listed = issues.errors + issues.warnings
        guard !listed.isEmpty else { return }
        Term.gap()
        var lines: [String] = []
        for issue in listed {
            let glyph = issue.severity == .error ? Glyph.fail.red.bold : Glyph.warn.yellow.bold
            let place = issue.path.isEmpty ? file : issue.path
            lines.append(Term.indent + glyph + " " + place.bold)
            for line in Ansi.wrap(issue.message, width: max(Screen.width - 8, 40)) {
                lines.append(Term.indent + "  " + line)
            }
        }
        Screen.print(lines.joined(separator: "\n"))
    }

    /// "1 error and 2 warnings".
    static func issueCount(_ issues: [ValidationIssue]) -> String {
        var parts: [String] = []
        if !issues.errors.isEmpty { parts.append(plural(issues.errors.count, "error").red) }
        if !issues.warnings.isEmpty { parts.append(plural(issues.warnings.count, "warning").yellow) }
        return parts.joined(separator: " and ")
    }

    static func location(_ issue: ValidationIssue, file: String) -> String {
        issue.path.isEmpty ? file : "\(file): \(issue.path)"
    }

    static func json<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        print(String(decoding: data, as: UTF8.self))
    }

    /// Mixed JSON objects (a bool next to a string or a list) that one dictionary type cannot hold.
    static func jsonObject(_ object: [String: Any]) throws {
        let data = try JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        print(String(decoding: data, as: UTF8.self))
    }

    /// "840ms", "1.3s", "2m05s".
    static func duration(_ elapsed: Duration) -> String {
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        if seconds < 1 { return "\(Int((seconds * 1000).rounded()))ms" }
        if seconds < 60 { return String(format: "%.1fs", seconds) }
        let whole = Int(seconds.rounded())
        return String(format: "%dm%02ds", whole / 60, whole % 60)
    }

    static func seconds(_ elapsed: Duration) -> Double {
        let value = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        return (value * 1000).rounded() / 1000
    }

    static func plural(_ count: Int, _ word: String) -> String {
        let suffix = word.hasSuffix("ch") || word.hasSuffix("s") ? "es" : "s"
        return "\(count) \(word)\(count == 1 ? "" : suffix)"
    }
}

extension GlobalOptions {
    /// Loads the lab file. On failure prints the problem and exits with status 1.
    func loadLab() throws -> LoadedLab {
        do {
            return try LabLoader.load(file: file, stateOverride: state)
        } catch {
            if json {
                try Output.json(ValidationReport(file: file, lab: nil, issues: [error.issue]))
            } else {
                Output.issues([error.issue], file: file)
            }
            throw ExitCode.failure
        }
    }

    /// Loads and validates. Prints problems; exits with status 1 on errors.
    /// Warnings are printed but do not stop the command.
    func loadValidLab() throws -> LoadedLab {
        let loaded = try loadLab()
        let issues = Composition.validate(loaded)
        if !json {
            Output.issues(issues, file: file)
        }
        if issues.hasErrors {
            if json {
                try Output.json(ValidationReport(file: file, lab: loaded.lab.name, issues: issues))
            } else {
                Term.error("\(file) has \(Output.issueCount(issues))")
            }
            throw ExitCode.failure
        }
        return loaded
    }
}

struct CommandFailure: Error, CustomStringConvertible {
    var message: String
    var description: String { message }
}

struct FailureReport: Encodable {
    var ok: Bool = false
    var error: String
}

extension GlobalOptions {
    /// Prints the message (or a JSON object) and returns an error the command should throw.
    func fail(_ message: String, detail: [String] = []) -> Error {
        Term.failure(message, detail: detail, json: json)
    }

    /// One control-socket call. A refusal is a command error, in text or JSON.
    func control(_ loaded: LoadedLab, _ request: ControlRequest) throws -> ControlResult {
        do {
            return try LabClient.call(loaded, request)
        } catch let error as ExitCode {
            throw error
        } catch {
            throw fail(String(describing: error))
        }
    }

    /// Asks on the terminal unless --yes was passed. Non-interactive runs must pass --yes.
    func confirm(_ prompt: String, yes: Bool) throws {
        if yes { return }
        guard isatty(STDIN_FILENO) == 1 else {
            throw fail("pass --yes to confirm")
        }
        guard Term.ask(prompt) else {
            throw fail("aborted, nothing changed")
        }
    }
}

/// JSON shape of `vz validate --json`.
struct ValidationReport: Encodable {
    let file: String
    let lab: String?
    let valid: Bool
    let issues: [ValidationIssue]

    init(file: String, lab: String?, issues: [ValidationIssue]) {
        self.file = file
        self.lab = lab
        self.valid = !issues.hasErrors
        self.issues = issues
    }
}
