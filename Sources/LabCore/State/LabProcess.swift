// LabProcess.swift
//
// The background lab process records its pid in <state>/lab.pid.
// A pid counts as "this lab" only while it is alive and runs a vz binary:
// after a crash the file stays, and macOS may give that pid to another program.

import Darwin
import Foundation

public enum LabProcess {
    public static func isAlive(_ pid: Int32) -> Bool {
        pid > 0 && kill(pid, 0) == 0
    }

    public static func readPID(at url: URL) -> Int32? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func writePID(_ pid: Int32, to url: URL) throws {
        try "\(pid)\n".write(to: url, atomically: true, encoding: .utf8)
    }

    public static func removePID(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    /// Pid of the lab that owns this state directory, if that process is alive.
    public static func running(_ state: StateDirectory) -> Int32? {
        guard let pid = readPID(at: state.pidFile), isAlive(pid), runsOurBinary(pid) else { return nil }
        return pid
    }

    /// True when `pid` runs an executable named vz.
    public static func runsOurBinary(_ pid: Int32) -> Bool {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return false }
        let path = String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
        return URL(fileURLWithPath: path).lastPathComponent == Product.name
    }
}
