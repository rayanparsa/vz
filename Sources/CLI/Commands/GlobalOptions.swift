import ArgumentParser

/// Options shared by every command.
struct GlobalOptions: ParsableArguments {
    @Option(name: [.short, .long], help: "Lab file.")
    var file: String = "lab.yaml"

    @Option(help: "Override the state directory set in the lab file.")
    var state: String?

    @Flag(help: "Machine-readable JSON output.")
    var json = false

    @Flag(name: .shortAndLong, help: "More logs. Repeat for debug (-vv).")
    var verbose: Int
}

/// Thrown by commands that are defined but not built yet.
struct NotImplemented: Error, CustomStringConvertible {
    let command: String
    var description: String { "'\(command)' is not implemented yet" }
}
