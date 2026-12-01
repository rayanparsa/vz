// LabLoader.swift
//
// Reads lab.yaml with Yams and resolves relative paths against the folder of
// the lab file.

import Foundation
import Yams

/// A lab together with where it was loaded from.
public struct LoadedLab: Sendable {
    public let lab: Lab
    /// Absolute URL of the lab file.
    public let file: URL
    /// State directory, after applying any --state override.
    public let stateDirectory: StateDirectory

    /// Folder that holds the lab file. Relative paths start here.
    public var directory: URL { file.deletingLastPathComponent() }

    /// Resolves a path from the lab file: absolute, ~/..., or relative to the lab file.
    public func resolve(_ path: String) -> URL {
        LabLoader.resolve(path, relativeTo: directory)
    }
}

public enum LabLoader {
    public static let defaultFileName = "lab.yaml"

    /// Loads and decodes a lab file. Does not run semantic validation.
    public static func load(file path: String, stateOverride: String? = nil) throws(LoadError) -> LoadedLab {
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let file = resolve(path, relativeTo: cwd).standardizedFileURL

        let text: String
        do {
            text = try String(contentsOf: file, encoding: .utf8)
        } catch {
            let reason =
                FileManager.default.fileExists(atPath: file.path) ? "\(error.localizedDescription)" : "no such file"
            throw .unreadable(path: file.path, reason: reason)
        }

        let lab = try decode(text)
        let directory = file.deletingLastPathComponent()
        let stateRoot: URL
        if let stateOverride {
            stateRoot = resolve(stateOverride, relativeTo: cwd)
        } else if let state = lab.state {
            stateRoot = resolve(state, relativeTo: directory)
        } else {
            stateRoot = StateDirectory.defaultRoot(lab: lab.name)
        }
        return LoadedLab(lab: lab, file: file, stateDirectory: StateDirectory(root: stateRoot.standardizedFileURL))
    }

    /// Decodes lab YAML text.
    public static func decode(_ text: String) throws(LoadError) -> Lab {
        do {
            return try YAMLDecoder().decode(Lab.self, from: text)
        } catch let error as DecodingError {
            throw describe(error)
        } catch let error as YamlError {
            throw .syntax("\(error)")
        } catch {
            throw .syntax("\(error)")
        }
    }

    static func resolve(_ path: String, relativeTo base: URL) -> URL {
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path)
        }
        if path == "~" || path.hasPrefix("~/") {
            let home = FileManager.default.homeDirectoryForCurrentUser
            return path == "~" ? home : home.appendingPathComponent(String(path.dropFirst(2)))
        }
        return base.appendingPathComponent(path)
    }

    static func describe(_ error: DecodingError) -> LoadError {
        switch error {
        case .keyNotFound(let key, let context):
            return .invalid(
                path: formatPath(context.codingPath),
                message: "missing required key '\(key.stringValue)'"
            )
        case .typeMismatch(let type, let context):
            return .invalid(path: formatPath(context.codingPath), message: "expected \(typeName(type))")
        case .valueNotFound(let type, let context):
            return .invalid(path: formatPath(context.codingPath), message: "expected \(typeName(type)), found null")
        case .dataCorrupted(let context):
            // Yams reports malformed YAML as dataCorrupted with the YamlError inside.
            if let yaml = context.underlyingError as? YamlError {
                return .syntax("\(yaml)")
            }
            return .invalid(path: formatPath(context.codingPath), message: cleanMessage(context.debugDescription))
        @unknown default:
            return .invalid(path: "", message: "\(error)")
        }
    }

    static func typeName(_ type: Any.Type) -> String {
        if type is String.Type { return "a string" }
        if type is Bool.Type { return "true or false" }
        if type is Int.Type || type is UInt16.Type { return "a number" }
        let name = String(describing: type)
        if name.hasPrefix("Array") { return "a list" }
        if name.hasPrefix("Dictionary") { return "a mapping" }
        return "a value of type \(name)"
    }

    /// Turns Codable's raw-value messages into something readable.
    static func cleanMessage(_ message: String) -> String {
        // "Cannot initialize Bus from invalid String value usbc"
        if message.hasPrefix("Cannot initialize "), let range = message.range(of: "invalid String value ") {
            let value = message[range.upperBound...]
            return "'\(value)' is not an allowed value"
        }
        return message
    }
}
