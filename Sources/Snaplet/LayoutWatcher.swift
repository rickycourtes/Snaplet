import AppKit
import ApplicationServices

/// Keeps the menu bar icon in step with the real layout by watching the frontmost app:
/// app switches, switching windows within an app, and windows being moved or resized by hand.
final class LayoutWatcher {
    static let shared = LayoutWatcher()

    private var observer: AXObserver?
    private var observedApp: AXUIElement?
    private var pending: DispatchWorkItem?
    private var watchedWindow: AXUIElement?

    /// Window-level events: the app element doesn't report a window closing or minimizing.
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification,
        kAXWindowMiniaturizedNotification,
    ]

    private static let notifications = [
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
        kAXWindowCreatedNotification,
        kAXApplicationActivatedNotification,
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
        // Windows hidden or restored (click the wallpaper) and similar changes send no notification.
        let slow = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.scheduleSync() }
        RunLoop.main.add(slow, forMode: .common)
        // While the mouse is down on a tracked window, follow it at the display's rate. Notifications
        // are too sparse and throttled to draw a smooth, exact picture of a drag.
        let frame = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.dragTick() }
        RunLoop.main.add(frame, forMode: .common)
    }

    private var dragging = false

    /// True while a drag is being followed frame by frame; full syncs wait so they can't blank the icon.
    var isFollowingDrag: Bool { dragging }

    private func dragTick() {
        let down = NSEvent.pressedMouseButtons & 1 != 0
        if down, let win = watchedWindow, WindowManager.shared.syncFast(win) {
            dragging = true
        } else if dragging {
            dragging = false
            scheduleSync()          // mouse released: settle with a full, authoritative sync
        }
    }

    private func watch(_ app: NSRunningApplication?) {
        detach()
        scheduleSync()
        // A freshly activated app may not report its window yet: look again shortly.
        for delay in [0.25, 0.75] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.scheduleSync() }
        }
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

    /// Follow the focused window so closing or minimizing it updates the icon.
    func watchWindow(_ win: AXUIElement?) {
        guard let obs = observer else { watchedWindow = nil; return }
        if let old = watchedWindow, let win, CFEqual(old, win) { return }
        if let old = watchedWindow {
            for n in Self.windowNotifications { AXObserverRemoveNotification(obs, old, n as CFString) }
        }
        watchedWindow = win
        if let win {
            for n in Self.windowNotifications { AXObserverAddNotification(obs, win, n as CFString, nil) }
        }
    }

    private func detach() {
        guard let obs = observer else { return }
        if let win = watchedWindow {
            for n in Self.windowNotifications { AXObserverRemoveNotification(obs, win, n as CFString) }
            watchedWindow = nil
        }
        if let el = observedApp {
            for n in Self.notifications { AXObserverRemoveNotification(obs, el, n as CFString) }
        }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = nil
        observedApp = nil
    }

    private var lastSync = Date.distantPast
    private static let interval: TimeInterval = 0.05

    /// Drags fire a stream of move/resize events: follow them live, at most every 50 ms,
    /// with a trailing sync so the final position always lands.
    func scheduleSync() {
        if dragging { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.lastSync = Date()
            WindowManager.shared.syncFromFocusedWindow()
        }
        pending = work
        let wait = max(0, Self.interval - Date().timeIntervalSince(lastSync))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }
}
