import ArgumentParser
import Foundation
import LabCore
import LabRuntime
import Noora

/// Human-readable output. `--json` does not come through here.
enum Term {
    static func success(_ message: String, next: [String] = []) {
        noora().success(.alert(text(message), takeaways: next.map(text)))
    }

    static func info(_ message: String, takeaways: [String] = []) {
        noora().info(.alert(text(message), takeaways: takeaways.map(text)))
    }

    static func warning(_ message: String, takeaway: String? = nil) {
        noora().warning(.alert(text(message), takeaway: takeaway.map(text)))
    }

    static func warnings(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        noora().warning(lines.map { WarningAlert.alert(text($0)) })
    }

    static func error(_ message: String, takeaways: [String] = []) {
        noora().error(.alert(text(message), takeaways: takeaways.map(text)))
    }

    static func section(_ title: String) {
        noora().passthrough("\n\(title)\n")
    }

    static func line(_ text: String) {
        noora().passthrough("\(text)\n")
    }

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

    static func table(_ headers: [String], _ rows: [[String]]) {
        guard !rows.isEmpty else { return }
        noora().table(headers: headers, rows: rows)
    }

    /// Same components as Noora's default, with "Next" where a follow-up command is listed.
    private static func noora() -> Noora {
        let base = Content.default
        let content = Content(
            errorAlertTitle: base.errorAlertTitle,
            errorAlertRecommendedTitle: "Next",
            warningAlertTitle: base.warningAlertTitle,
            warningAlertRecommendedTitle: base.warningAlertRecommendedTitle,
            successAlertTitle: base.successAlertTitle,
            successAlertRecommendedTitle: "Next",
            infoAlertTitle: base.infoAlertTitle,
            infoAlertRecommendedTitle: "Next",
            choicePromptFilterTitle: base.choicePromptFilterTitle,
            choicePromptInstructionWithoutFilter: base.choicePromptInstructionWithoutFilter,
            choicePromptInstructionWithFilter: base.choicePromptInstructionWithFilter,
            choicePromptInstructionIsFiltering: base.choicePromptInstructionIsFiltering,
            multipleChoicePromptFilterTitle: base.multipleChoicePromptFilterTitle,
            multipleChoicePromptErrorTitle: base.multipleChoicePromptErrorTitle,
            multipleChoicePromptInstructionWithoutFilter: base.multipleChoicePromptInstructionWithoutFilter,
            multipleChoicePromptInstructionWithFilter: base.multipleChoicePromptInstructionWithFilter,
            multipleChoicePromptInstructionIsFiltering: base.multipleChoicePromptInstructionIsFiltering,
            textPromptValidationErrorsTitle: base.textPromptValidationErrorsTitle,
            yesOrNoChoicePromptInstruction: base.yesOrNoChoicePromptInstruction,
            yesOrNoChoicePromptPositiveText: base.yesOrNoChoicePromptPositiveText,
            yesOrNoChoicePromptNegativeText: base.yesOrNoChoicePromptNegativeText
        )
        return Noora(content: content)
    }

    /// Prints the message and returns an error ArgumentParser will not also print.
    /// Takeaways are labeled as next steps, so a log or a file path stays in the message.
    static func failure(_ message: String, json: Bool = false) -> Error {
        if json {
            try? Output.json(FailureReport(error: message))
            return ExitCode.failure
        }
        error(message)
        return ExitCode.failure
    }

    private static func text(_ value: String) -> TerminalText {
        TerminalText(stringLiteral: value)
    }
}

/// Printing helpers shared by commands.
enum Output {
    /// Prints issues: one alert, or a table when there are several.
    static func issues(_ issues: [ValidationIssue], file: String) {
        let listed = issues.errors + issues.warnings
        guard !listed.isEmpty else { return }
        if listed.count == 1, let issue = listed.first {
            let place = Self.location(issue, file: file)
            let line = place.isEmpty ? issue.message : "\(place): \(issue.message)"
            if issue.severity == .error {
                Term.error(line)
            } else {
                Term.warning(line)
            }
            return
        }
        Term.table(
            ["Severity", "Location", "Message"],
            listed.map { [$0.severity.rawValue, Self.location($0, file: file), $0.message] }
        )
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

    /// "840 ms", "1.3 s", "2 min 05 s".
    static func duration(_ elapsed: Duration) -> String {
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        if seconds < 1 { return "\(Int((seconds * 1000).rounded())) ms" }
        if seconds < 60 { return String(format: "%.1f s", seconds) }
        let whole = Int(seconds.rounded())
        return String(format: "%d min %02d s", whole / 60, whole % 60)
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
    func fail(_ message: String) -> Error {
        Term.failure(message, json: json)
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
        FileHandle.standardError.write(Data("\(prompt) [y/N] ".utf8))
        let answer = readLine()?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        guard answer == "y" || answer == "yes" else {
            throw fail("aborted")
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
