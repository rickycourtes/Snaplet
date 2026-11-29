import AppKit
import ApplicationServices

/// Moves/resizes the frontmost window through the Accessibility API.
/// All rects here are in "AX space": origin at the top-left of the primary display, y grows downward.
final class WindowManager {
    static let shared = WindowManager()

    private var settings: Settings { .shared }

    // Remember the last thing we did, so repeated presses can be detected even when an app
    // refuses the exact size (e.g. terminals snapping to a character grid, min-size windows).
    private var lastWindow: AXUIElement?
    private var lastCommand: Command?
    private var lastFrame: CGRect = .zero

    // MARK: Entry point

    func perform(_ cmd: Command) {
        guard AXIsProcessTrusted() else {
            Permissions.promptForAccessibility()
            return
        }
        if cmd == .cycleSize { cycleSize(); return }

        guard let win = focusedWindow(), let frame = frame(of: win) else {
            NSSound.beep()
            return
        }
        let screen = screen(containing: frame)

        switch cmd {
        case .left, .right, .top, .bottom:
            snap(win, frame: frame, screen: screen, direction: cmd)
        case .maximize:
            apply(win, usable(screen), command: .maximize, screen: screen, hud: "Maximize")
        case .center:
            let area = usable(screen)
            let size = CGSize(width: min(frame.width, area.width), height: min(frame.height, area.height))
            let r = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                           width: size.width, height: size.height)
            apply(win, r, command: .center, screen: screen, hud: "Center")
        case .nextDisplay:
            moveToNextDisplay(win, frame: frame, from: screen)
        case .cycleSize:
            break
        }
    }

    /// Match the menu bar icon (and current size) to how the focused window is actually snapped,
    /// so it's right at launch and after switching apps, not only after the next shortcut.
    func syncFromFocusedWindow() {
        guard AXIsProcessTrusted(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let win = focusedWindow(), let frame = frame(of: win) else { return }
        let screen = screen(containing: frame)
        // Exact match against any enabled size first.
        for dir in [Command.left, .right, .top, .bottom] {
            for size in settings.enabledSizes where approxEqual(frame, rect(for: dir, in: screen, size: size)) {
                update(dir, size)
                return
            }
        }
        if approxEqual(frame, usable(screen)) { update(.maximize, nil); return }
        // Nudged frames: take the anchored edge and the nearest enabled size.
        guard let dir = [Command.left, .right, .top, .bottom].first(where: { isAnchored(frame, to: $0, in: screen) }) else {
            // Not in any layout (dragged, resized, centered): draw the window where it really is.
            setFreeform(frame, on: screen)
            return
        }
        let full = usableNoGap(screen)
        let ratio = (dir == .left || dir == .right) ? frame.width / full.width : frame.height / full.height
        guard let size = settings.enabledSizes.min(by: { abs($0 - ratio) < abs($1 - ratio) }) else { return }
        update(dir, size)
    }

    private func update(_ dir: Command, _ size: Double?) {
        if settings.freeformFrame != nil { settings.freeformFrame = nil }
        if settings.lastDirection != dir { settings.lastDirection = dir }
        if let size, abs(settings.currentSize - size) > 0.001 { settings.currentSize = size }
    }

    private func setFreeform(_ frame: CGRect, on screen: NSScreen) {
        let a = usableNoGap(screen)
        let r = CGRect(x: (frame.minX - a.minX) / a.width, y: (frame.minY - a.minY) / a.height,
                       width: frame.width / a.width, height: frame.height / a.height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !r.isNull, settings.freeformFrame.map({ !approxEqual($0, r, tol: 0.005) }) ?? true else { return }
        settings.freeformFrame = r
    }

    // MARK: Snapping

    private func snap(_ win: AXUIElement, frame: CGRect, screen: NSScreen, direction: Command) {
        let size = settings.currentSize
        let target = rect(for: direction, in: screen, size: size)
        let repeated = approxEqual(frame, target)
            || (sameWindow(win, lastWindow) && lastCommand == direction && approxEqual(frame, lastFrame))

        guard repeated else {
            apply(win, target, command: direction, screen: screen, hud: hudText(direction, size))
            return
        }

        switch settings.repeatBehavior {
        case .moveToDisplay:
            if let next = adjacentScreen(from: screen, direction: direction) {
                // Like Windows: Left when already on the left half → right half of the display to the left.
                let dir = direction.opposite
                apply(win, rect(for: dir, in: next, size: size), command: dir, screen: next,
                      hud: hudText(dir, size))
                return
            }
            // No display that way: fall back to cycling the size.
            fallthrough
        case .cycleSize:
            let newSize = settings.advanceSize()
            apply(win, rect(for: direction, in: screen, size: newSize), command: direction,
                  screen: screen, hud: hudText(direction, newSize))
        case .nothing:
            break
        }
    }

    private func cycleSize() {
        let newSize = settings.advanceSize()
        if let win = focusedWindow(), let frame = frame(of: win) {
            let screen = screen(containing: frame)
            var dir: Command?
            if sameWindow(win, lastWindow), let c = lastCommand, c.isSnap,
               approxEqual(frame, lastFrame) || isAnchored(frame, to: c, in: screen) {
                dir = c
            } else {
                // Not snapped (e.g. resized by hand): snap toward whichever edge it's closest to.
                dir = inferSnapDirection(frame, screen: screen) ?? nearestEdge(frame, in: screen)
            }
            if let dir {
                apply(win, rect(for: dir, in: screen, size: newSize), command: dir, screen: screen,
                      hud: hudText(dir, newSize))
                return
            }
        } else {
            showHUD("Size \(Settings.label(for: newSize))", command: .left, on: NSScreen.main)
        }
    }

    private func inferSnapDirection(_ frame: CGRect, screen: NSScreen) -> Command? {
        for dir in [Command.left, .right, .top, .bottom] {
            for opt in Settings.sizeOptions where approxEqual(frame, rect(for: dir, in: screen, size: opt.value)) {
                return dir
            }
        }
        // Apps often nudge the frame (min sizes, character grids, title-bar snapping), so fall back
        // to "which screen edge is the window pinned to, spanning the full other axis".
        for dir in [Command.left, .right, .top, .bottom] where isAnchored(frame, to: dir, in: screen) {
            return dir
        }
        return nil
    }

    /// The screen edge the window is closest to; ties go to left/right, matching the default snaps.
    private func nearestEdge(_ f: CGRect, in screen: NSScreen) -> Command {
        let a = usableNoGap(screen)
        let gaps: [(Command, CGFloat)] = [
            (.left, f.minX - a.minX), (.right, a.maxX - f.maxX),
            (.top, f.minY - a.minY), (.bottom, a.maxY - f.maxY),
        ]
        return gaps.min { $0.1 < $1.1 }!.0
    }

    /// True when the window hugs the snap edge for `dir` and spans the full perpendicular axis,
    /// without filling the whole screen (that's a maximize, not a snap).
    private func isAnchored(_ f: CGRect, to dir: Command, in screen: NSScreen) -> Bool {
        let full = rect(for: dir, in: screen, size: 1)
        let tol: CGFloat = 24
        let fullWidth = abs(f.minX - full.minX) < tol && abs(f.maxX - full.maxX) < tol
        let fullHeight = abs(f.minY - full.minY) < tol && abs(f.maxY - full.maxY) < tol
        switch dir {
        case .left: return abs(f.minX - full.minX) < tol && fullHeight && !fullWidth
        case .right: return abs(f.maxX - full.maxX) < tol && fullHeight && !fullWidth
        case .top: return abs(f.minY - full.minY) < tol && fullWidth && !fullHeight
        case .bottom: return abs(f.maxY - full.maxY) < tol && fullWidth && !fullHeight
        default: return false
        }
    }

    private func moveToNextDisplay(_ win: AXUIElement, frame: CGRect, from screen: NSScreen) {
        let screens = NSScreen.screens.sorted {
            $0.frame.minX != $1.frame.minX ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY
        }
        guard screens.count > 1, let idx = screens.firstIndex(of: screen) else { NSSound.beep(); return }
        let dest = screens[(idx + 1) % screens.count]

        // If the window is snapped, re-snap it on the destination; otherwise keep its relative position.
        if let dir = (sameWindow(win, lastWindow) && approxEqual(frame, lastFrame) && (lastCommand?.isSnap ?? false))
            ? lastCommand : inferSnapDirection(frame, screen: screen) {
            apply(win, rect(for: dir, in: dest, size: settings.currentSize), command: dir, screen: dest,
                  hud: "Display \((screens.firstIndex(of: dest) ?? 0) + 1)")
            return
        }
        let src = usableNoGap(screen), dst = usableNoGap(dest)
        let w = min(frame.width * dst.width / src.width, dst.width)
        let h = min(frame.height * dst.height / src.height, dst.height)
        let x = dst.minX + (frame.minX - src.minX) / src.width * dst.width
        let y = dst.minY + (frame.minY - src.minY) / src.height * dst.height
        var r = CGRect(x: x, y: y, width: w, height: h)
        r.origin.x = max(dst.minX, min(r.minX, dst.maxX - w))
        r.origin.y = max(dst.minY, min(r.minY, dst.maxY - h))
        apply(win, r, command: .nextDisplay, screen: dest, hud: "Display \((screens.firstIndex(of: dest) ?? 0) + 1)")
    }

    // MARK: Geometry

    private var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// Convert a Cocoa (bottom-left origin) rect into AX space.
    private func toAX(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    private func usableNoGap(_ screen: NSScreen) -> CGRect { toAX(screen.visibleFrame) }

    /// Visible area (minus menu bar & Dock), inset by half the gap so adjacent windows end up `gap` apart.
    private func usable(_ screen: NSScreen) -> CGRect {
        let g = settings.gap
        return usableNoGap(screen).insetBy(dx: g, dy: g)
    }

    private func rect(for dir: Command, in screen: NSScreen, size: Double) -> CGRect {
        let g = settings.gap
        let a = usableNoGap(screen).insetBy(dx: g / 2, dy: g / 2)
        var r: CGRect
        switch dir {
        case .left: r = CGRect(x: a.minX, y: a.minY, width: a.width * size, height: a.height)
        case .right: r = CGRect(x: a.maxX - a.width * size, y: a.minY, width: a.width * size, height: a.height)
        case .top: r = CGRect(x: a.minX, y: a.minY, width: a.width, height: a.height * size)
        case .bottom: r = CGRect(x: a.minX, y: a.maxY - a.height * size, width: a.width, height: a.height * size)
        default: r = a
        }
        return r.insetBy(dx: g / 2, dy: g / 2).integral
    }

    private func screen(containing frame: CGRect) -> NSScreen {
        var best: NSScreen?
        var bestArea: CGFloat = 0
        for s in NSScreen.screens {
            let i = toAX(s.frame).intersection(frame)
            let area = i.isNull ? 0 : i.width * i.height
            if area > bestArea { bestArea = area; best = s }
        }
        return best ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func adjacentScreen(from screen: NSScreen, direction: Command) -> NSScreen? {
        let cur = toAX(screen.frame)
        let others = NSScreen.screens.filter { $0 != screen }.map { ($0, toAX($0.frame)) }
        let tol: CGFloat = 2
        let candidates = others.filter { _, f in
            switch direction {
            case .left: return f.maxX <= cur.minX + tol
            case .right: return f.minX >= cur.maxX - tol
            case .top: return f.maxY <= cur.minY + tol
            case .bottom: return f.minY >= cur.maxY - tol
            default: return false
            }
        }
        func dist(_ f: CGRect) -> CGFloat { hypot(f.midX - cur.midX, f.midY - cur.midY) }
        return candidates.min { dist($0.1) < dist($1.1) }?.0
    }

    private func approxEqual(_ a: CGRect, _ b: CGRect, tol: CGFloat = 8) -> Bool {
        abs(a.minX - b.minX) < tol && abs(a.minY - b.minY) < tol
            && abs(a.width - b.width) < tol && abs(a.height - b.height) < tol
    }

    // MARK: Accessibility plumbing

    private func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &value) == .success,
           let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() {
            return (v as! AXUIElement)
        }
        if AXUIElementCopyAttributeValue(axApp, kAXMainWindowAttribute as CFString, &value) == .success,
           let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() {
            return (v as! AXUIElement)
        }
        return nil
    }

    private func frame(of win: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &p)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }

    private func setFrame(_ win: AXUIElement, _ r: CGRect) {
        // Some apps animate every AX change when "enhanced user interface" is on; turn it off briefly.
        var pid: pid_t = 0
        AXUIElementGetPid(win, &pid)
        let app = AXUIElementCreateApplication(pid)
        let enhanced = "AXEnhancedUserInterface" as CFString
        var wasEnhanced: CFTypeRef?
        AXUIElementCopyAttributeValue(app, enhanced, &wasEnhanced)
        let restore = (wasEnhanced as? Bool) == true
        if restore { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanFalse) }

        var pos = r.origin, size = r.size
        let posVal = AXValueCreate(.cgPoint, &pos)!
        let sizeVal = AXValueCreate(.cgSize, &size)!
        // size → position → size: handles moving between displays of different sizes.
        AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, sizeVal)
        AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, posVal)
        AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, sizeVal)

        if restore { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanTrue) }
    }

    private func apply(_ win: AXUIElement, _ r: CGRect, command: Command, screen: NSScreen, hud: String) {
        setFrame(win, r)
        var actual = frame(of: win) ?? r
        // If the app refused the size (e.g. a minimum width), keep it pinned to the snap edge
        // instead of letting it hang off the screen.
        var fixed = actual
        switch command {
        case .right where abs(actual.maxX - r.maxX) > 2: fixed.origin.x = r.maxX - actual.width
        case .bottom where abs(actual.maxY - r.maxY) > 2: fixed.origin.y = r.maxY - actual.height
        default: break
        }
        if fixed.origin != actual.origin {
            var p = fixed.origin
            AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
            actual = frame(of: win) ?? fixed
        }
        lastWindow = win
        lastCommand = command
        lastFrame = actual
        if command.isSnap || command == .maximize {
            update(command, nil)
        } else {
            setFreeform(actual, on: screen)   // centered / moved windows keep their own size
        }
        showHUD(hud, command: command, on: screen)
    }

    private func sameWindow(_ a: AXUIElement?, _ b: AXUIElement?) -> Bool {
        guard let a, let b else { return false }
        return CFEqual(a, b)
    }

    // MARK: HUD

    private func hudText(_ dir: Command, _ size: Double) -> String {
        if size >= 0.999 { return "Full" }   // a full-size snap fills the screen whatever the direction
        let name: String
        switch dir {
        case .left: name = "Left"
        case .right: name = "Right"
        case .top: name = "Top"
        case .bottom: name = "Bottom"
        default: name = dir.title
        }
        return "\(name) \(Settings.label(for: size))"
    }

    private func showHUD(_ text: String, command: Command, on screen: NSScreen?) {
        guard settings.showHUD, let screen else { return }
        let image = SnapIcon.image(command, size: settings.currentSize, canvas: SnapIcon.hudSize)
        HUD.shared.show(text, image: image, on: screen)
    }
}

enum Permissions {
    static func promptForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
