import Carbon
import Foundation

/// Global hotkeys via Carbon's RegisterEventHotKey (no Accessibility permission needed for this part).
final class HotkeyManager {
    static let shared = HotkeyManager()

    var onCommand: ((Command) -> Void)?
    private(set) var failed: Set<Command> = []

    private var refs: [EventHotKeyRef] = []
    private var idToCommand: [UInt32: Command] = [:]
    private var installed = false
    private var suspended = false
    private let signature: OSType = 0x534E_504C // 'SNPL'

    private func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hkID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            if status == noErr { HotkeyManager.shared.fire(hkID.id) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func fire(_ id: UInt32) {
        guard let cmd = idToCommand[id] else { return }
        DispatchQueue.main.async { self.onCommand?(cmd) }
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
            } else {
                failed.insert(cmd)
            }
        }
    }

    func unregisterAll() {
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
