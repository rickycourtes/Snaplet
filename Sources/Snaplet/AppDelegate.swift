import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // Menu bar icon mirrors the focused window's real frame.
        Settings.shared.$window
            .sink { [weak self] shape in
                guard let button = self?.statusItem.button else { return }
                if let shape {
                    button.image = SnapIcon.image(frame: shape.frame)
                    button.toolTip = "Snaplet — width \(Self.name(shape.width)), height \(Self.name(shape.height))"
                } else {
                    button.image = SnapIcon.emptyImage()
                    button.toolTip = "Snaplet — no window"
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

        if !AXIsProcessTrusted() { Permissions.repairAccessibility() }

        // Keep the icon in step with the real layout: at launch, on app/window switches and manual resizes.
        LayoutWatcher.shared.start()

        UpdateChecker.shared.startAutomaticChecks()
        // Turning the setting on checks right away (if a day has passed); turning it off hides a found update.
        Settings.shared.$checkForUpdates
            .dropFirst()
            .sink { on in if on { UpdateChecker.shared.startAutomaticChecks() } }
            .store(in: &cancellables)
    }

    // Rebuilt every time it opens so shortcuts, size and permission state are always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        // Never trust a stale icon state: re-read the focused window as the menu opens.
        WindowManager.shared.syncFromFocusedWindow()
        let s = Settings.shared
        let trusted = AXIsProcessTrusted()
        // Window commands have nothing to act on without a focused window: grey them out.
        let hasWindow = s.window != nil
        menu.autoenablesItems = false

        if !trusted {
            let warn = NSMenuItem(title: "Grant Accessibility Access…", action: #selector(openAX), keyEquivalent: "")
            warn.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            warn.target = self
            menu.addItem(warn)
            menu.addItem(.separator())
        } else if !hasWindow {
            let none = NSMenuItem(title: "No window selected", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
            menu.addItem(.separator())
        }

        if s.checkForUpdates, let release = UpdateChecker.shared.available {
            let installing = UpdateChecker.shared.installing
            let title = installing ? "Installing Snaplet \(release.version)…" : "Update Available: Snaplet \(release.version)…"
            let update = NSMenuItem(title: title, action: installing ? nil : #selector(showUpdate), keyEquivalent: "")
            update.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
            update.target = self
            menu.addItem(update)
            menu.addItem(.separator())
        }

        for cmd in Command.allCases {
            let item = NSMenuItem(title: cmd.title, action: #selector(runCommand(_:)), keyEquivalent: "")
            item.target = self
            // Auto Arrange works on the whole display, so it doesn't need a focused window.
            item.isEnabled = cmd == .autoArrange ? trusted : hasWindow
            item.representedObject = cmd.rawValue
            item.image = SnapIcon.image(cmd, size: 0.5)
            if let hk = s.hotkeys[cmd], let key = hk.menuKeyEquivalent {
                item.keyEquivalent = key
                item.keyEquivalentModifierMask = hk.cocoaModifiers
            }
            menu.addItem(item)
            if cmd == .bottom || cmd == .center || cmd == .cycleHeight || cmd == .nextDisplay { menu.addItem(.separator()) }
        }

        // Picking a size here resizes the focused window.
        for (title, axis, icon, ratio) in [("Width", Layout.Axis.width, Command.left, s.window?.width),
                                           ("Height", Layout.Axis.height, Command.top, s.window?.height)] {
            let current = ratio.flatMap { s.size(matching: $0) }
            let sizeItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            sizeItem.image = SnapIcon.image(icon, size: current ?? 0.5)
            let sub = NSMenu()
            for v in s.enabledSizes.sorted() {
                let it = NSMenuItem(title: Settings.label(for: v),
                                    action: axis == .width ? #selector(pickWidth(_:)) : #selector(pickHeight(_:)),
                                    keyEquivalent: "")
                it.target = self
                it.representedObject = v
                it.image = SnapIcon.image(icon, size: v)
                it.state = current == v ? .on : .off
                sub.addItem(it)
            }
            sizeItem.submenu = sub
            sizeItem.isEnabled = hasWindow
            menu.addItem(sizeItem)
        }

        menu.addItem(.separator())
        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        prefs.isEnabled = true
        menu.addItem(prefs)
        menu.addItem(.separator())
        let version = NSMenuItem(title: "Snaplet \(UpdateChecker.currentVersion)", action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
        let check = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        check.target = self
        check.isEnabled = true
        check.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        menu.addItem(check)
        menu.addItem(NSMenuItem(title: "Quit Snaplet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func runCommand(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let cmd = Command(rawValue: raw) else { return }
        // Let the menu close first so the target app's window is focused again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { WindowManager.shared.perform(cmd) }
    }

    @objc private func pickWidth(_ sender: NSMenuItem) { pick(sender, .width) }
    @objc private func pickHeight(_ sender: NSMenuItem) { pick(sender, .height) }

    private func pick(_ sender: NSMenuItem, _ axis: Layout.Axis) {
        guard let v = sender.representedObject as? Double else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { WindowManager.shared.setSize(v, axis) }
    }

    private static func name(_ ratio: Double) -> String {
        Settings.shared.size(matching: ratio).map(Settings.label(for:)) ?? "Custom"
    }

    @objc private func checkForUpdates() { UpdateChecker.shared.check(userInitiated: true) }

    @objc private func showUpdate() {
        if let release = UpdateChecker.shared.available { UpdateChecker.shared.promptToInstall(release) }
    }

    @objc private func openAX() {
        if !AXIsProcessTrusted() { Permissions.repairAccessibility() }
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
