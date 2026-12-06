// DisplayHost.swift
//
// Graphics windows live in the lab process, because the VZVirtualMachine
// cannot move to another process. `vz node display` asks for one over the socket.

import AppKit
import LabCore
import Virtualization

//
// The lab process runs NSApplication.run() as its main loop (see main.swift),
// as an accessory app without a Dock icon. Opening a window makes it a regular
// app so the window can take focus; closing the last one hides it again.

@MainActor
public final class DisplayHost: NSObject, NSWindowDelegate {
    private var windows: [String: NSWindow] = [:]

    /// `display` is the guest's first screen: the window opens with its shape.
    func open(node: String, vm: VZVirtualMachine, display: LabCore.Display) {
        let app = NSApplication.shared
        if let existing = windows[node] {
            app.setActivationPolicy(.regular)
            existing.makeKeyAndOrderFront(nil)
            app.activate(ignoringOtherApps: true)
            return
        }
        app.setActivationPolicy(.regular)
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        let size = NSRect(origin: .zero, size: Self.windowSize(for: display, fitting: screen))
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
        window.contentAspectRatio = NSSize(width: display.width, height: display.height)
        window.contentView = view
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        windows[node] = window
        app.activate(ignoringOtherApps: true)
    }

    /// The display's size in points, shrunk to 90% of the screen when larger,
    /// so the window has the guest's shape and no black bars.
    nonisolated static func windowSize(for display: LabCore.Display, fitting screen: CGSize) -> CGSize {
        let width = Double(display.width)
        let height = Double(display.height)
        let scale = min(1, screen.width * 0.9 / width, screen.height * 0.9 / height)
        return CGSize(width: (width * scale).rounded(), height: (height * scale).rounded())
    }

    public func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== window }
        if windows.isEmpty {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
    }
}
