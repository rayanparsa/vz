// LabCompletion.swift
//
// Candidates for shell completion of arguments: node, link and port names
// from the lab file, and bundled example names. The shell runs this on every
// TAB, so it reads the file loosely (a lab being edited still completes) and
// returns nothing instead of failing.

import Foundation
import Yams

public enum LabCompletion {
    /// The lab file the command line names with `-f` or `--file`, or lab.yaml.
    /// `words` are the shell words as typed, quotes included.
    public static func labFile(in words: [String]) -> String {
        var file = "lab.yaml"
        var index = words.startIndex
        while index < words.endIndex {
            let word = words[index]
            if word == "--" { break }
            if word == "-f" || word == "--file", index + 1 < words.endIndex {
                file = unquote(words[index + 1])
                index += 2
                continue
            }
            if word.hasPrefix("--file=") {
                file = unquote(String(word.dropFirst("--file=".count)))
            }
            index += 1
        }
        return file
    }

    /// Node names, in file order.
    public static func nodes(in words: [String]) -> [String] {
        nodes(of: read(labFile(in: words))).map(\.name)
    }

    /// Link names, sorted.
    public static func links(in words: [String]) -> [String] {
        let links = read(labFile(in: words))?["links"] as? [String: Any] ?? [:]
        return links.keys.sorted()
    }

    /// `node/interface` for every interface of every node.
    public static func ports(in words: [String]) -> [String] {
        nodes(of: read(labFile(in: words))).flatMap { node in
            node.interfaces.map { "\(node.name)/\($0)" }
        }
    }

    /// Example folders ("14-ospf-triangle") while the word is empty or starts
    /// with a digit, the names after the number ("ospf-triangle") otherwise.
    /// `vz init --example` takes either.
    public static func examples(folders: [String], prefix: String) -> [String] {
        if prefix.isEmpty || prefix.first?.isNumber == true { return folders }
        return folders.compactMap { folder in
            folder.split(separator: "-", maxSplits: 1).dropFirst().first.map(String.init)
        }
    }

    /// The image kind (`disk`, `iso`, `ipsw`) named on an `image pull` command line. Default: disk.
    public static func imageKind(in words: [String]) -> ImageKind {
        words.lazy.compactMap(ImageKind.init(rawValue:)).first ?? .disk
    }

    private static func nodes(of lab: [String: Any]?) -> [(name: String, interfaces: [String])] {
        let nodes = lab?["nodes"] as? [Any] ?? []
        return nodes.compactMap { item in
            guard let node = item as? [String: Any], let name = node["name"] as? String else { return nil }
            let interfaces = (node["interfaces"] as? [Any] ?? []).compactMap {
                ($0 as? [String: Any])?["name"] as? String
            }
            return (name, interfaces)
        }
    }

    private static func read(_ path: String) -> [String: Any]? {
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let file = LabLoader.resolve(path, relativeTo: cwd)
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        return (try? Yams.load(yaml: text)) as? [String: Any]
    }

    /// `'my lab.yaml'`, `"my lab.yaml"` and `my\ lab.yaml` as the shell would pass them.
    private static func unquote(_ word: String) -> String {
        if word.count >= 2, let first = word.first, first == "'" || first == "\"", word.last == first {
            return String(word.dropFirst().dropLast())
        }
        return word.replacingOccurrences(of: "\\", with: "")
    }
}
