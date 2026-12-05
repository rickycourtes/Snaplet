import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // Menu bar icon mirrors the real layout: the last snap at the current size, or the window's
        // actual frame when it isn't in any layout.
        let st = Settings.shared
        st.$currentSize.combineLatest(st.$lastDirection, st.$freeformFrame, st.$noWindow.combineLatest(st.$customSize).map(\.0))
            .sink { [weak self] size, dir, free, noWindow in
                guard let button = self?.statusItem.button else { return }
                if noWindow {
                    button.image = SnapIcon.emptyImage()
                    button.toolTip = "Snaplet — no window"
                } else if let free {
                    button.image = SnapIcon.image(frame: free)
                    button.toolTip = st.customSize ? "Snaplet — custom size" : "Snaplet — snap size \(Settings.label(for: size))"
                } else {
                    button.image = SnapIcon.image(dir, size: size)
                    button.toolTip = "Snaplet — snap size \(Settings.label(for: size))"
                }
                // Draw now, not when the main thread is next free (it may be busy resizing a window).
                button.displayIfNeeded()
                CATransaction.flush()
            }
            .store(in: &cancellables)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        HotkeyManager.shared.onCommand = { cmd in WindowManager.shared.perform(cmd) }
        Settings.shared.$hotkeys
            .sink { HotkeyManager.shared.register($0) }
            .store(in: &cancellables)

        if !AXIsProcessTrusted() { Permissions.promptForAccessibility() }

        // Keep the icon in step with the real layout: at launch, on app/window switches and manual resizes.
        LayoutWatcher.shared.start()
    }

    // Rebuilt every time it opens so shortcuts, size and permission state are always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = Settings.shared

        if !AXIsProcessTrusted() {
            let warn = NSMenuItem(title: "Grant Accessibility Access…", action: #selector(openAX), keyEquivalent: "")
            warn.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            warn.target = self
            menu.addItem(warn)
            menu.addItem(.separator())
        }

        let next = s.enabledSizes[((s.enabledSizes.firstIndex { abs($0 - s.currentSize) < 0.001 } ?? -1) + 1) % s.enabledSizes.count]
        for cmd in Command.allCases {
            var title = cmd.title
            if cmd.isSnap { title += " (\(s.customSize ? "Custom" : Settings.label(for: s.snapSize)))" }
            if cmd == .cycleSize { title += " → \(Settings.label(for: next))" }
            let item = NSMenuItem(title: title, action: #selector(runCommand(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = cmd.rawValue
            // Toggle shows the size you'll get next; snaps show the current size.
            item.image = cmd == .cycleSize
                ? SnapIcon.image(.left, size: next)
                : SnapIcon.image(cmd, size: cmd.isSnap ? s.snapSize : s.currentSize)
            if let hk = s.hotkeys[cmd], let key = hk.menuKeyEquivalent {
                item.keyEquivalent = key
                item.keyEquivalentModifierMask = hk.cocoaModifiers
            }
            menu.addItem(item)
            if cmd == .bottom || cmd == .center { menu.addItem(.separator()) }
        }

        let sizeItem = NSMenuItem(title: "Snap Size", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for v in s.enabledSizes {
            let it = NSMenuItem(title: Settings.label(for: v), action: #selector(pickSize(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = v
            it.image = SnapIcon.image(.left, size: v)
            it.state = !s.customSize && abs(v - s.currentSize) < 0.001 ? .on : .off
            sub.addItem(it)
        }
        sizeItem.submenu = sub
        menu.addItem(sizeItem)

        menu.addItem(.separator())
        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        menu.addItem(NSMenuItem(title: "Quit Snaplet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func runCommand(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let cmd = Command(rawValue: raw) else { return }
        // Let the menu close first so the target app's window is focused again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { WindowManager.shared.perform(cmd) }
    }

    @objc private func pickSize(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? Double { Settings.shared.currentSize = v }
    }

    @objc private func openAX() {
        Permissions.promptForAccessibility()
        Permissions.openAccessibilitySettings()
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 480),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Snaplet Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView())
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
