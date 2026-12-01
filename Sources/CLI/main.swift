// main.swift
//
// Entry point. `vz __run-lab` is the background process that owns a
// lab's VMs and their graphics windows. AppKit windows only work when
// NSApplication.run() owns the main thread from the start, so that command
// runs inside a real app main loop. Swift's async main cannot be used there:
// it exits the process as soon as AppKit stops its run loop.
//
// Every other command runs the usual async entry point on a plain run loop.

import AppKit
import Foundation

if CommandLine.arguments.dropFirst().first == RunLab.configuration.commandName {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        await RootCommand.main()
        exit(0)
    }
    app.run()
} else {
    Task { @MainActor in
        await RootCommand.main()
        exit(0)
    }
    CFRunLoopRun()
}
