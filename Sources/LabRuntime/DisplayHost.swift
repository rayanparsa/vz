// DisplayHost.swift
//
// Graphics windows live in the lab process, because the VZVirtualMachine
// cannot move to another process. `vz node display` asks for one over the socket.

import AppKit
import Virtualization
import LabCore

//
// The lab process runs NSApplication.run() as its main loop (see main.swift),
// as an accessory app without a Dock icon. Opening a window makes it a regular
// app so the window can take focus; closing the last one hides it again.

@MainActor
public final class DisplayHost: NSObject, NSWindowDelegate {
    private var windows: [String: NSWindow] = [:]

    func open(node: String, vm: VZVirtualMachine) {
        let app = NSApplication.shared
        if let existing = windows[node] {
            app.setActivationPolicy(.regular)
            existing.makeKeyAndOrderFront(nil)
            app.activate(ignoringOtherApps: true)
            return
        }
        app.setActivationPolicy(.regular)
        let size = NSRect(x: 0, y: 0, width: 1280, height: 800)
        let view = VZVirtualMachineView(frame: size)
        view.capturesSystemKeys = true
        view.adaptor = VZVirtualMachineViewAdaptor(virtualMachine: vm)
        let window = NSWindow(
            contentRect: size,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(Product.name) \(node)"
        window.contentView = view
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        windows[node] = window
        app.activate(ignoringOtherApps: true)
    }

    public func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== window }
        if windows.isEmpty {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
    }
}
