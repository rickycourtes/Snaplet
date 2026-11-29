import AppKit
import ApplicationServices

/// Keeps the menu bar icon in step with the real layout by watching the frontmost app:
/// app switches, switching windows within an app, and windows being moved or resized by hand.
final class LayoutWatcher {
    static let shared = LayoutWatcher()

    private var observer: AXObserver?
    private var observedApp: AXUIElement?
    private var pending: DispatchWorkItem?

    private static let notifications = [
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
        kAXWindowMovedNotification,
        kAXWindowResizedNotification,
    ]

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.watch(app)
        }
        watch(NSWorkspace.shared.frontmostApplication)
    }

    private func watch(_ app: NSRunningApplication?) {
        detach()
        scheduleSync()
        guard AXIsProcessTrusted(), let app,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }

        var obs: AXObserver?
        let callback: AXObserverCallback = { _, _, _, _ in LayoutWatcher.shared.scheduleSync() }
        guard AXObserverCreate(app.processIdentifier, callback, &obs) == .success, let obs else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        for n in Self.notifications {
            AXObserverAddNotification(obs, element, n as CFString, nil)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = obs
        observedApp = element
    }

    private func detach() {
        guard let obs = observer else { return }
        if let el = observedApp {
            for n in Self.notifications { AXObserverRemoveNotification(obs, el, n as CFString) }
        }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = nil
        observedApp = nil
    }

    /// Drags fire a stream of move/resize events; only look once things settle.
    func scheduleSync() {
        pending?.cancel()
        let work = DispatchWorkItem { WindowManager.shared.syncFromFocusedWindow() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }
}
