import AppKit
import Carbon

// MARK: - Commands

enum Command: String, CaseIterable, Codable, Identifiable {
    case left, right, top, bottom, maximize, center, cycleSize, cycleHeight, nextDisplay, autoArrange

    var id: String { rawValue }

    var title: String {
        switch self {
        case .left: return "Snap Left"
        case .right: return "Snap Right"
        case .top: return "Snap Top"
        case .bottom: return "Snap Bottom"
        case .maximize: return "Maximize"
        case .center: return "Center"
        case .cycleSize: return "Toggle Width"
        case .cycleHeight: return "Toggle Height"
        case .nextDisplay: return "Move to Next Display"
        case .autoArrange: return "Auto Arrange"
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
        case .cycleSize: return "arrow.left.and.right"
        case .cycleHeight: return "arrow.up.and.down"
        case .nextDisplay: return "display.2"
        case .autoArrange: return "rectangle.3.group"
        }
    }

    var isSnap: Bool { [.left, .right, .top, .bottom].contains(self) }

    var shortTitle: String { title.replacingOccurrences(of: "Snap ", with: "") }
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
        .cycleHeight: Hotkey(keyCode: 49, modifiers: ctrlOpt | UInt32(shiftKey), keyLabel: "Space"),
        .nextDisplay: Hotkey(keyCode: 124, modifiers: ctrlOpt | UInt32(cmdKey), keyLabel: "→"),
        .autoArrange: Hotkey(keyCode: 0, modifiers: ctrlOpt, keyLabel: "A"),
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

struct WindowShape: Equatable {
    /// The window as a fraction of the screen (0…1, y down).
    var frame: CGRect
    var width: Double
    var height: Double
}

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

    /// The enabled size a window is at, if any.
    func size(matching ratio: Double) -> Double? {
        enabledSizes.first { abs($0 - ratio) < Layout.tolerance }
    }

    private let d = UserDefaults.standard

    @Published var hotkeys: [Command: Hotkey] { didSet { saveHotkeys() } }
    @Published var enabledSizes: [Double] {
        didSet {
            if enabledSizes.isEmpty { enabledSizes = [0.5] }
            d.set(enabledSizes, forKey: "enabledSizes")
        }
    }
    /// The focused window as it really is, for the menu bar icon and menu; nil when there is none.
    @Published private(set) var window: WindowShape?
    @Published var middleStops: Bool { didSet { d.set(middleStops, forKey: "middleStops") } }
    @Published var gap: Double { didSet { d.set(gap, forKey: "gap") } }
    @Published var showHUD: Bool { didSet { d.set(showHUD, forKey: "showHUD") } }
    @Published var animate: Bool { didSet { d.set(animate, forKey: "animateResize") } }
    @Published var repeatBehavior: RepeatBehavior { didSet { d.set(repeatBehavior.rawValue, forKey: "repeatBehavior") } }
    @Published var checkForUpdates: Bool { didSet { d.set(checkForUpdates, forKey: "checkForUpdates") } }

    func show(_ shape: WindowShape?) {
        if window != shape { window = shape }
    }

    private init() {
        // Settings saved under the bundle ID Snaplet used before 3.6 (local.snaplet): copy them over once.
        if !d.bool(forKey: "migratedFromLocalSnaplet") {
            for (key, value) in d.persistentDomain(forName: "local.snaplet") ?? [:] where d.object(forKey: key) == nil {
                d.set(value, forKey: key)
            }
            d.set(true, forKey: "migratedFromLocalSnaplet")
        }
        if let data = d.data(forKey: "hotkeys"),
           let raw = try? JSONDecoder().decode([String: Hotkey].self, from: data) {
            var map: [Command: Hotkey] = [:]
            for (k, v) in raw { if let c = Command(rawValue: k) { map[c] = v } }
            // Shortcuts saved before a command existed: add its default once, if the keys are free.
            for (cmd, flag) in [(Command.cycleHeight, "addedHeightToggle"), (.autoArrange, "addedAutoArrange")] {
                if !d.bool(forKey: flag), map[cmd] == nil, let hk = Hotkey.defaults[cmd],
                   !map.values.contains(where: { $0.keyCode == hk.keyCode && $0.modifiers == hk.modifiers }) {
                    map[cmd] = hk
                }
            }
            hotkeys = map
        } else {
            hotkeys = Hotkey.defaults
        }
        enabledSizes = (d.array(forKey: "enabledSizes") as? [Double]) ?? [1.0 / 2.0, 2.0 / 3.0, 1.0 / 3.0, 1.0]
        middleStops = d.object(forKey: "middleStops") as? Bool ?? true
        gap = d.object(forKey: "gap") as? Double ?? 0
        showHUD = d.object(forKey: "showHUD") as? Bool ?? false
        animate = d.object(forKey: "animateResize") as? Bool ?? true
        repeatBehavior = RepeatBehavior(rawValue: d.string(forKey: "repeatBehavior") ?? "") ?? .moveToDisplay
        checkForUpdates = d.object(forKey: "checkForUpdates") as? Bool ?? true
        saveHotkeys()   // didSet doesn't run from init
        d.set(true, forKey: "addedHeightToggle")
        d.set(true, forKey: "addedAutoArrange")
        if enabledSizes.isEmpty { enabledSizes = [0.5] }
    }

    private func saveHotkeys() {
        var raw: [String: Hotkey] = [:]
        for (k, v) in hotkeys { raw[k.rawValue] = v }
        if let data = try? JSONEncoder().encode(raw) { d.set(data, forKey: "hotkeys") }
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
}
