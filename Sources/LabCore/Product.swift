// Product.swift
//
// Every name the tool shows to the outside world, in one place. Code never
// spells the product name itself: it builds messages, paths and variable
// names from these values. To rename the tool, change this file and the
// places outside Swift that must carry the name: Package.swift (package and
// product name), the Makefile and the docs.

public enum Product {
    /// The command, the binary and the share/<name> folder.
    public static let name = "vz"
    /// Folder under the home directory for images, state and the lab registry.
    public static let dataDirectory = ".vz"
    /// Prefix of the environment variables, for example VZ_HOME.
    public static let environmentPrefix = "VZ"
    /// The SwiftPM resource bundle of the CLI target: <package name>_<target name>.
    public static let resourceBundle = "\(name)_CLI.bundle"
    /// The release workflow sets these from the tag, commit and run before it
    /// builds. Local builds keep "dev".
    public static let version = "dev"
    public static let commit = ""
    public static let run = ""
    /// For --version: "1.1.0 (commit abc1234, release #12)".
    public static var fullVersion: String {
        let details = [commit.isEmpty ? "" : "commit \(commit.prefix(7))", run].filter { !$0.isEmpty }
        return details.isEmpty ? version : "\(version) (\(details.joined(separator: ", ")))"
    }
    /// Where editors fetch the lab file's JSON Schema. Also its $id in schema/27.json.
    public static let schemaURL = "https://raw.githubusercontent.com/rayanparsa/vz/refs/heads/main/schema/27.json"

    /// An environment variable name, for example "VZ_HOME" for "HOME".
    public static func environment(_ suffix: String) -> String {
        "\(environmentPrefix)_\(suffix)"
    }
}
