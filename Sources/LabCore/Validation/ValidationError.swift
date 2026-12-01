// ValidationError.swift
//
// Problems found in a lab file, with a path into the file
// (nodes[2].interfaces[1].attach) and a clear message.

import Foundation

public struct ValidationIssue: Sendable, Equatable, CustomStringConvertible, Encodable {
    public enum Severity: String, Sendable, Encodable {
        case error, warning
    }

    public var severity: Severity
    /// Location in the lab file, e.g. "nodes[2].interfaces[1].attach".
    public var path: String
    public var message: String

    public init(_ severity: Severity, _ path: String, _ message: String) {
        self.severity = severity
        self.path = path
        self.message = message
    }

    public var description: String {
        path.isEmpty ? "\(severity): \(message)" : "\(severity): \(path): \(message)"
    }
}

extension Array where Element == ValidationIssue {
    public var errors: [ValidationIssue] { filter { $0.severity == .error } }
    public var warnings: [ValidationIssue] { filter { $0.severity == .warning } }
    public var hasErrors: Bool { contains { $0.severity == .error } }
}

/// Errors that stop loading before validation can run.
public enum LoadError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The file could not be read.
    case unreadable(path: String, reason: String)
    /// The YAML itself is malformed.
    case syntax(String)
    /// The YAML is well formed but does not match the lab file format.
    case invalid(path: String, message: String)

    public var description: String {
        switch self {
        case .unreadable(let path, let reason): "cannot read \(path): \(reason)"
        case .syntax(let message): "YAML syntax error: \(message)"
        case .invalid(let path, let message): path.isEmpty ? message : "\(path): \(message)"
        }
    }

    /// The same problem as an issue, so callers can print everything one way.
    public var issue: ValidationIssue {
        switch self {
        case .invalid(let path, let message): ValidationIssue(.error, path, message)
        default: ValidationIssue(.error, "", description)
        }
    }
}

/// Formats a Codable coding path as "nodes[2].interfaces[1].attach".
func formatPath(_ codingPath: [any CodingKey]) -> String {
    var result = ""
    for key in codingPath {
        if let index = key.intValue {
            result += "[\(index)]"
        } else {
            result += result.isEmpty ? key.stringValue : ".\(key.stringValue)"
        }
    }
    return result
}
