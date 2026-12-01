// DataHome.swift
//
// Everything vz keeps for the user lives under one directory:
//
//   ~/.vz/              ($VZ_HOME, when set to an absolute path)
//   ├── state/<lab>/        default state directory of each lab
//   ├── labs/               one record per lab, running or stopped (vz ls)
//   ├── images/             base images from vz image pull
//   └── cache/              downloads kept so a pull does not fetch twice; safe to delete

import Foundation

public enum DataHome {
    public static let environmentVariable = Product.environment("HOME")

    /// ~/.vz, or $VZ_HOME. A relative $VZ_HOME is ignored: the lab
    /// process runs in the lab file's folder, so a relative path would point
    /// somewhere else there.
    public static var root: URL {
        if let value = ProcessInfo.processInfo.environment[environmentVariable] {
            let expanded = (value as NSString).expandingTildeInPath
            if expanded.hasPrefix("/") {
                return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(Product.dataDirectory, isDirectory: true)
    }

    /// Parent of the default per-lab state directories.
    public static var state: URL { root.appendingPathComponent("state", isDirectory: true) }

    /// One record per lab, kept until vz destroy (see LabRegistry).
    public static var labs: URL { root.appendingPathComponent("labs", isDirectory: true) }

    /// Base images written by `vz image pull`.
    public static var images: URL { root.appendingPathComponent("images", isDirectory: true) }

    /// Downloaded archives and other files that can be fetched again.
    public static var cache: URL { root.appendingPathComponent("cache", isDirectory: true) }

    /// `path` with the home directory written as `~`, the way a lab file can use it.
    public static func tildePath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}
