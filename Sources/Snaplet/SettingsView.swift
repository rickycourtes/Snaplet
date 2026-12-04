import SwiftUI
import ServiceManagement
import ApplicationServices

struct SettingsView: View {
    var body: some View {
        TabView {
            ShortcutsTab().tabItem { Label("Shortcuts", systemImage: "keyboard") }
            SizesTab().tabItem { Label("Sizes", systemImage: "aspectratio") }
            GeneralTab().tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 500, height: 480)
    }
}

// MARK: - Shortcuts

private struct ShortcutsTab: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section {
                ForEach(Command.allCases) { cmd in
                    HStack {
                        Label {
                            Text(cmd.title)
                        } icon: {
                            SnapIconView(command: cmd == .cycleSize ? .left : cmd,
                                         size: cmd == .cycleSize ? settings.nextSize : settings.currentSize)
                        }
                        Spacer()
                        ShortcutRecorder(command: cmd)
                    }
                }
            } footer: {
                Text("Click a shortcut, then press the new key combination. ⎋ cancels, ⌫ clears it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Spacer()
                    Button("Restore Defaults") { settings.hotkeys = Hotkey.defaults }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct ShortcutRecorder: View {
    let command: Command
    @ObservedObject private var settings = Settings.shared
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(action: { recording ? stop() : start() }) {
            Text(recording ? "Type shortcut…" : (settings.hotkeys[command]?.display ?? "None"))
                .font(.system(.body, design: .rounded).weight(.medium))
                .frame(minWidth: 110)
                .foregroundStyle(recording ? Color.accentColor : (settings.hotkeys[command] == nil ? .secondary : .primary))
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotkeyManager.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func handle(_ e: NSEvent) {
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if e.keyCode == 53 && mods.isEmpty { stop(); return }                      // Esc
        if (e.keyCode == 51 || e.keyCode == 117) && mods.isEmpty {                 // Delete
            settings.setHotkey(nil, for: command); stop(); return
        }
        guard !mods.isEmpty || Hotkey.functionKeyCodes.contains(e.keyCode) else {
            NSSound.beep()   // require a modifier so plain keys keep typing normally
            return
        }
        let hk = Hotkey(keyCode: UInt32(e.keyCode), modifiers: Hotkey.carbonModifiers(from: mods),
                        keyLabel: Hotkey.label(for: e))
        settings.setHotkey(hk, for: command)
        stop()
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        if recording {
            recording = false
            HotkeyManager.shared.resume()
        }
    }
}

// MARK: - Sizes

private struct SizesTab: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section("Current snap size") {
                Picker("Size", selection: $settings.currentSize) {
                    ForEach(settings.enabledSizes, id: \.self) { v in
                        Text(Settings.label(for: v)).tag(v)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                SizePreview(size: settings.currentSize)
                    .frame(height: 90)
            }
            Section {
                ForEach(Settings.sizeOptions) { opt in
                    Toggle(isOn: Binding(
                        get: { settings.isSizeEnabled(opt.value) },
                        set: { settings.setSize(opt.value, enabled: $0) })) {
                        Label { Text(opt.label) } icon: { SnapIconView(command: .left, size: opt.value) }
                    }
                }
            } header: {
                Text("Sizes the toggle cycles through")
            } footer: {
                Text("Press \(settings.hotkeys[.cycleSize]?.display ?? "the Toggle Snap Size shortcut") to switch to the next size. The frontmost window is re-snapped at the new size.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// SwiftUI wrapper for the size-accurate icon; tints with the current foreground style.
struct SnapIconView: View {
    let command: Command
    let size: Double
    var body: some View {
        Image(nsImage: SnapIcon.image(command, size: size))
            .renderingMode(.template)
            .animation(.easeInOut(duration: 0.2), value: size)
    }
}

private struct SizePreview: View {
    let size: Double
    var body: some View {
        HStack(spacing: 24) {
            Spacer()
            screen { g in
                RoundedRectangle(cornerRadius: 3).fill(Color.accentColor)
                    .frame(width: g.size.width * size)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            screen { g in
                RoundedRectangle(cornerRadius: 3).fill(Color.accentColor)
                    .frame(height: g.size.height * size)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            Spacer()
        }
        .animation(.easeInOut(duration: 0.2), value: size)
    }

    private func screen<C: View>(@ViewBuilder _ content: @escaping (GeometryProxy) -> C) -> some View {
        GeometryReader { g in content(g) }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1.5))
            .aspectRatio(16 / 10, contentMode: .fit)
    }
}

// MARK: - General

private struct GeneralTab: View {
    @ObservedObject private var settings = Settings.shared
    @State private var trusted = AXIsProcessTrusted()
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("When a direction is pressed again") {
                Picker("Repeat press", selection: $settings.repeatBehavior) {
                    ForEach(RepeatBehavior.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Text("Example: with a window on the left half, pressing Left again moves it to the right half of the display on your left. If there's no display that way, nothing happens. Only the Toggle Snap Size shortcut changes the size.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Appearance") {
                HStack {
                    Text("Gap between windows")
                    Slider(value: $settings.gap, in: 0...40, step: 2)
                    Text("\(Int(settings.gap)) pt").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                Toggle("Show on-screen indicator", isOn: $settings.showHUD)
            }
            Section("System") {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                        }
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }))
                if let loginError {
                    Text(loginError).font(.footnote).foregroundStyle(.red)
                }
                HStack {
                    Image(systemName: trusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(trusted ? .green : .orange)
                    Text(trusted ? "Accessibility access granted" : "Accessibility access needed to move windows")
                    Spacer()
                    if !trusted {
                        Button("Open Settings") { Permissions.openAccessibilitySettings() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(timer) { _ in trusted = AXIsProcessTrusted() }
    }
}
