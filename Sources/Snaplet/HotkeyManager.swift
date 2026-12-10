import Carbon
import CoreGraphics
import Foundation

/// Global hotkeys via Carbon's RegisterEventHotKey (no Accessibility permission needed for this part).
final class HotkeyManager {
    static let shared = HotkeyManager()

    var onCommand: ((Command) -> Void)?
    private(set) var failed: Set<Command> = []

    private var refs: [EventHotKeyRef] = []
    private var idToCommand: [UInt32: Command] = [:]
    private var keyCodes: [Command: UInt32] = [:]
    private var installed = false
    private var suspended = false
    private let signature: OSType = 0x534E_504C // 'SNPL'
    /// Steps a size toggle while its shortcut is held down.
    private var repeatTimer: Timer?
    /// Commands that keep firing while held: one step at once, then after `repeatDelay`, then every `repeatInterval`.
    private static let repeating: Set<Command> = [.cycleSize, .cycleHeight]
    private static let repeatDelay: TimeInterval = 0.5
    private static let repeatInterval: TimeInterval = 0.4

    private func installHandler() {
        guard !installed else { return }
        installed = true
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hkID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            guard status == noErr else { return noErr }
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
                HotkeyManager.shared.release()
            } else {
                HotkeyManager.shared.fire(hkID.id)
            }
            return noErr
        }, 2, &specs, nil, nil)
    }

    private func fire(_ id: UInt32) {
        guard let cmd = idToCommand[id], let key = keyCodes[cmd] else { return }
        // While a window glide is running it holds the main queue, so a press can't wait there:
        // handle it right now (it just queues the command and cuts the glide short).
        let handle = {
            self.stopRepeat()
            self.onCommand?(cmd)
            guard Self.repeating.contains(cmd) else { return }
            // Held down: keep stepping at a steady pace until the key is released.
            // The release event can go missing, so each step also checks the key is still down.
            let step: () -> Bool = { [weak self] in
                guard let self, CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(key)) else {
                    self?.stopRepeat(); return false
                }
                self.onCommand?(cmd)
                return true
            }
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: Self.repeatDelay, repeats: false) { [weak self] _ in
                guard let self, step() else { return }
                self.repeatTimer = Timer.scheduledTimer(withTimeInterval: Self.repeatInterval, repeats: true) { _ in
                    _ = step()
                }
            }
        }
        if WindowManager.shared.busy { handle() } else { DispatchQueue.main.async(execute: handle) }
    }

    private func release() {
        let stop = { self.stopRepeat() }
        if WindowManager.shared.busy { stop() } else { DispatchQueue.main.async(execute: stop) }
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    func register(_ map: [Command: Hotkey]) {
        installHandler()
        unregisterAll()
        guard !suspended else { return }
        failed = []
        for (i, cmd) in Command.allCases.enumerated() {
            guard let hk = map[cmd] else { continue }
            let hkID = EventHotKeyID(signature: signature, id: UInt32(i + 1))
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(hk.keyCode, hk.modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                idToCommand[hkID.id] = cmd
                keyCodes[cmd] = hk.keyCode
            } else {
                failed.insert(cmd)
            }
        }
    }

    func unregisterAll() {
        stopRepeat()
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        idToCommand = [:]
    }

    /// Temporarily disable all hotkeys (while recording a new shortcut).
    func suspend() {
        suspended = true
        unregisterAll()
    }

    func resume() {
        suspended = false
        register(Settings.shared.hotkeys)
    }
}
