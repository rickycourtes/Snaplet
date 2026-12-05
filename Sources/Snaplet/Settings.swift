import AppKit
import Carbon

// MARK: - Commands

enum Command: String, CaseIterable, Codable, Identifiable {
    case left, right, top, bottom, maximize, center, cycleSize, nextDisplay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .left: return "Snap Left"
        case .right: return "Snap Right"
        case .top: return "Snap Top"
        case .bottom: return "Snap Bottom"
        case .maximize: return "Maximize"
        case .center: return "Center"
        case .cycleSize: return "Toggle Snap Size"
        case .nextDisplay: return "Move to Next Display"
        }
    }

    var symbol: String {
        switch self {
        case .left: return "rectangle.lefthalf.filled"
        case .right: return "rectangle.righthalf.filled"
        case .top: return "rectangle.tophalf.filled"
        case .bottom: return "rectangle.bottomhalf.filled"
        case .maximize: return "rectangle.fill"
        case .center: return "rectangle.center.inset.filled"
        case .cycleSize: return "aspectratio"
        case .nextDisplay: return "display.2"
        }
    }

    var isSnap: Bool { [.left, .right, .top, .bottom].contains(self) }

    var opposite: Command {
        switch self {
        case .left: return .right
        case .right: return .left
        case .top: return .bottom
        case .bottom: return .top
        default: return self
        }
    }
}

// MARK: - Hotkey

struct Hotkey: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon modifier mask
    var keyLabel: String

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + keyLabel
    }

    var cocoaModifiers: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        return f
    }

    /// Key equivalent string for showing the shortcut in an NSMenu, when representable.
    var menuKeyEquivalent: String? {
        func fn(_ c: Int) -> String { String(Character(UnicodeScalar(UInt32(c))!)) }
        switch keyCode {
        case 123: return fn(NSLeftArrowFunctionKey)
        case 124: return fn(NSRightArrowFunctionKey)
        case 125: return fn(NSDownArrowFunctionKey)
        case 126: return fn(NSUpArrowFunctionKey)
        case 36: return "\r"
        case 49: return " "
        case 48: return "\t"
        default:
            return keyLabel.count == 1 ? keyLabel.lowercased() : nil
        }
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }

    static let functionKeyCodes: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113]

    static func label(for event: NSEvent) -> String {
        let special: [UInt16: String] = [
            123: "←", 124: "→", 125: "↓", 126: "↑",
            36: "↩", 76: "⌤", 49: "Space", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋",
            115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
            105: "F13", 107: "F14", 113: "F15",
        ]
        if let s = special[event.keyCode] { return s }
        return (event.charactersIgnoringModifiers ?? "?").uppercased()
    }

    static let ctrlOpt = UInt32(controlKey | optionKey)

    static let defaults: [Command: Hotkey] = [
        .left: Hotkey(keyCode: 123, modifiers: ctrlOpt, keyLabel: "←"),
        .right: Hotkey(keyCode: 124, modifiers: ctrlOpt, keyLabel: "→"),
        .top: Hotkey(keyCode: 126, modifiers: ctrlOpt, keyLabel: "↑"),
        .bottom: Hotkey(keyCode: 125, modifiers: ctrlOpt, keyLabel: "↓"),
        .maximize: Hotkey(keyCode: 36, modifiers: ctrlOpt, keyLabel: "↩"),
        .center: Hotkey(keyCode: 8, modifiers: ctrlOpt, keyLabel: "C"),
        .cycleSize: Hotkey(keyCode: 49, modifiers: ctrlOpt, keyLabel: "Space"),
        .nextDisplay: Hotkey(keyCode: 124, modifiers: ctrlOpt | UInt32(cmdKey), keyLabel: "→"),
    ]
}

// MARK: - Repeat behavior

enum RepeatBehavior: String, CaseIterable, Codable, Identifiable {
    case moveToDisplay, nothing
    var id: String { rawValue }
    var title: String {
        switch self {
        case .moveToDisplay: return "Move to the display in that direction"
        case .nothing: return "Do nothing"
        }
    }
}

// MARK: - Settings store

struct SizeOption: Identifiable, Hashable {
    let value: Double
    let label: String
    var id: Double { value }
}

final class Settings: ObservableObject {
    static let shared = Settings()

    static let sizeOptions: [SizeOption] = [
        SizeOption(value: 1.0 / 2.0, label: "½"),
        SizeOption(value: 2.0 / 3.0, label: "⅔"),
        SizeOption(value: 1.0 / 3.0, label: "⅓"),
        SizeOption(value: 3.0 / 4.0, label: "¾"),
        SizeOption(value: 1.0 / 4.0, label: "¼"),
        SizeOption(value: 0.6, label: "60%"),
        SizeOption(value: 0.4, label: "40%"),
        SizeOption(value: 1.0, label: "Full"),
    ]

    static func label(for size: Double) -> String {
        sizeOptions.first { abs($0.value - size) < 0.001 }?.label ?? "\(Int(size * 100))%"
    }

    private let d = UserDefaults.standard

    @Published var hotkeys: [Command: Hotkey] { didSet { saveHotkeys() } }
    /// The size a directional snap actually uses: at Full it falls back to the enabled size closest to half.
    var snapSize: Double {
        guard currentSize >= 0.999,
              let smaller = enabledSizes.filter({ $0 < 0.999 }).min(by: { abs($0 - 0.5) < abs($1 - 0.5) })
        else { return currentSize }
        return smaller
    }

    @Published var enabledSizes: [Double] { didSet { d.set(enabledSizes, forKey: "enabledSizes"); fixCurrentSize() } }
    @Published var currentSize: Double { didSet { d.set(currentSize, forKey: "currentSize") } }
    /// Most recent layout (snap direction, center or maximize), so the menu bar icon matches the window it just placed.
    @Published var lastDirection: Command { didSet { d.set(lastDirection.rawValue, forKey: "lastDirection") } }
    /// Set while the focused window isn't in any layout: its frame as a fraction of the screen (0…1, y down).
    @Published var freeformFrame: CGRect?
    /// Set while the frontmost app has no window to snap, so the icon doesn't show a closed window's layout.
    @Published var noWindow = false
    /// Set while the focused window's size isn't one of the presets, so menus say "Custom".
    @Published var customSize = false
    @Published var gap: Double { didSet { d.set(gap, forKey: "gap") } }
    @Published var showHUD: Bool { didSet { d.set(showHUD, forKey: "showHUD") } }
    @Published var repeatBehavior: RepeatBehavior { didSet { d.set(repeatBehavior.rawValue, forKey: "repeatBehavior") } }

    private init() {
        if let data = d.data(forKey: "hotkeys"),
           let raw = try? JSONDecoder().decode([String: Hotkey].self, from: data) {
            var map: [Command: Hotkey] = [:]
            for (k, v) in raw { if let c = Command(rawValue: k) { map[c] = v } }
            hotkeys = map
        } else {
            hotkeys = Hotkey.defaults
        }
        enabledSizes = (d.array(forKey: "enabledSizes") as? [Double]) ?? [1.0 / 2.0, 2.0 / 3.0, 1.0 / 3.0, 1.0]
        currentSize = d.object(forKey: "currentSize") as? Double ?? 0.5
        lastDirection = Command(rawValue: d.string(forKey: "lastDirection") ?? "").flatMap { SnapIcon.supports($0) ? $0 : nil } ?? .left
        gap = d.object(forKey: "gap") as? Double ?? 0
        showHUD = d.object(forKey: "showHUD") as? Bool ?? true
        repeatBehavior = RepeatBehavior(rawValue: d.string(forKey: "repeatBehavior") ?? "") ?? .moveToDisplay
        fixCurrentSize()
    }

    private func saveHotkeys() {
        var raw: [String: Hotkey] = [:]
        for (k, v) in hotkeys { raw[k.rawValue] = v }
        if let data = try? JSONEncoder().encode(raw) { d.set(data, forKey: "hotkeys") }
    }

    private func fixCurrentSize() {
        if enabledSizes.isEmpty { enabledSizes = [0.5]; return }
        if !enabledSizes.contains(where: { abs($0 - currentSize) < 0.001 }) {
            currentSize = enabledSizes[0]
        }
    }

    /// Assign a shortcut, removing it from any other command that used the same combo.
    func setHotkey(_ hk: Hotkey?, for cmd: Command) {
        var map = hotkeys
        if let hk {
            for (c, other) in map where c != cmd && other.keyCode == hk.keyCode && other.modifiers == hk.modifiers {
                map[c] = nil
            }
        }
        map[cmd] = hk
        hotkeys = map
    }

    func isSizeEnabled(_ v: Double) -> Bool { enabledSizes.contains { abs($0 - v) < 0.001 } }

    func setSize(_ v: Double, enabled: Bool) {
        if enabled {
            guard !isSizeEnabled(v) else { return }
            let order = Settings.sizeOptions.map(\.value)
            enabledSizes = (enabledSizes + [v]).sorted {
                (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99)
            }
        } else {
            guard enabledSizes.count > 1 else { return }   // keep at least one
            enabledSizes.removeAll { abs($0 - v) < 0.001 }
        }
    }

    /// The size the toggle will switch to next.
    /// Smallest to largest, then back to the smallest (Full → smallest preset).
    /// Which way the size toggle is heading: up to Full, then back down to the smallest, and so on.
    var sizeGrowing = true

    var nextSize: Double { nextSize(after: currentSize) }

    /// The next preset from `size` in the toggle's direction, turning around at either end.
    /// `extra` is one more stop (a window's own custom size) between the presets.
    func nextSize(after size: Double, extra: Double? = nil) -> Double {
        let list = (enabledSizes + (extra.map { [$0] } ?? [])).sorted()
        let up = list.first { $0 > size + 0.001 }, down = list.last { $0 < size - 0.001 }
        return (sizeGrowing ? up ?? down : down ?? up) ?? list[0]
    }

    @discardableResult
    func advanceSize() -> Double { advanceSize(from: currentSize) }

    /// Step the toggle from `size` (the window's real size, which may be custom) and remember the direction.
    @discardableResult
    func advanceSize(from size: Double, extra: Double? = nil) -> Double {
        let next = nextSize(after: size, extra: extra)
        sizeGrowing = next > size
        currentSize = next
        return next
    }
}
