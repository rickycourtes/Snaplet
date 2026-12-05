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
    /// The app refused the last snap's size (fixed-width windows like System Settings).
    private var lastLimited = false
    /// Axes on which the app refused to grow the last window (a fixed or maximum width/height).
    private var growRefusedW = false, growRefusedH = false
    /// The axis (.top vertical, .left horizontal) of the middle the last apply put the window in
    /// (or Full from there), so the toggle stays there.
    private var lastMiddle: Command?
    /// Width / height of a centered window, kept while the toggle scales it (Full loses the shape).
    private var centerAspect: CGFloat = 16 / 10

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
            // The toggle now scales it around the center (a full-screen window keeps the screen's shape).
            lastMiddle = .center
            centerAspect = r.width / max(r.height, 1)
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
              NSWorkspace.shared.frontmostApplication != nil else { return }
        // No window left (last one closed, app quit, only the desktop): show an empty screen.
        guard let win = focusedWindow(), let frame = frame(of: win) else {
            LayoutWatcher.shared.watchWindow(nil)
            if !settings.noWindow { settings.noWindow = true }
            return
        }
        LayoutWatcher.shared.watchWindow(win)
        if settings.noWindow { settings.noWindow = false }
        // Still exactly where we last put it: keep the size we chose, even if the app refused it
        // (fixed-width windows), or the size cycle would get reset after every toggle.
        if sameWindow(win, lastWindow), approxEqual(frame, lastFrame), let c = lastCommand, c.isSnap || c == .maximize {
            if lastLimited { setFreeform(frame, on: screen(containing: frame)) } else { update(c, nil) }
            return
        }
        let screen = screen(containing: frame)
        // A window filling the screen is maximized, not "Left at Full": checking this first keeps the
        // snap size where it was, so the menu doesn't flip every direction to Full.
        // Apps that fill the screen themselves (edge to edge, ignoring the gap) count as maximized too.
        let edge = usableNoGap(screen)
        if approxEqual(frame, usable(screen)) || (frame.width >= edge.width * 0.97 && frame.height >= edge.height * 0.97) {
            update(.maximize, nil); return
        }
        // Exact match against any enabled size.
        for dir in [Command.left, .right, .top, .bottom] {
            for size in settings.enabledSizes where approxEqual(frame, rect(for: dir, in: screen, size: size)) {
                update(dir, size)
                return
            }
        }
        // Nudged frames: take the anchored edge and the nearest enabled size.
        // Snapped to a middle at a preset size: draw it as it is, keeping the size.
        if let axis = middleAxis(frame, in: screen),
           let size = nearPreset(frame, direction: axis, screen: screen) {
            if settings.customSize { settings.customSize = false }
            if abs(settings.currentSize - size) > 0.001 { settings.currentSize = size }
            setFreeform(frame, on: screen)
            return
        }
        guard let dir = [Command.left, .right, .top, .bottom].first(where: { isAnchored(frame, to: $0, in: screen) }) else {
            // Not in any layout (dragged, resized, centered): draw the window where it really is.
            setCustom(frame, on: screen)
            return
        }
        let full = usableNoGap(screen)
        // Covers the whole screen (native full screen, or maximized give or take a few points).
        if frame.width >= full.width * 0.97, frame.height >= full.height * 0.97 { update(.maximize, nil); return }
        let ratio = (dir == .left || dir == .right) ? frame.width / full.width : frame.height / full.height
        // Only a width (or height) close to a preset counts as that preset; anything else is a custom
        // size, drawn where the window really is rather than labelled with the nearest preset.
        guard let size = settings.enabledSizes.min(by: { abs($0 - ratio) < abs($1 - ratio) }),
              abs(size - ratio) < Self.presetTolerance else {
            setCustom(frame, on: screen)
            return
        }
        update(dir, size)
        // Kept its own height (or width) across the snap axis: show the real shape too.
        if !approxEqual(frame, rect(for: dir, in: screen, size: size)) { setFreeform(frame, on: screen) }
    }

    private func update(_ dir: Command, _ size: Double?) {
        if settings.freeformFrame != nil { settings.freeformFrame = nil }
        if settings.customSize { settings.customSize = false }
        if settings.lastDirection != dir { settings.lastDirection = dir }
        if let size, abs(settings.currentSize - size) > 0.001 { settings.currentSize = size }
        // Snaps keep the window's own size: a maximized window is at Full, so snapping it stays full.
        // Only the size toggle moves it on (up to Full, then back down).
        if dir == .maximize, settings.isSizeEnabled(1.0), settings.currentSize < 0.999 {
            settings.currentSize = 1.0
        }
    }

    /// `frame` as a fraction of the screen's usable area (0…1, y down), for drawing it in an icon.
    private func normalized(_ frame: CGRect, on screen: NSScreen) -> CGRect? {
        let a = usableNoGap(screen)
        let r = CGRect(x: (frame.minX - a.minX) / a.width, y: (frame.minY - a.minY) / a.height,
                       width: frame.width / a.width, height: frame.height / a.height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return r.isNull ? nil : r
    }

    /// The focused window isn't at any preset size: show it as it is and label it Custom.
    private func setCustom(_ frame: CGRect, on screen: NSScreen) {
        setFreeform(frame, on: screen)
        if !settings.customSize { settings.customSize = true }
    }

    private func setFreeform(_ frame: CGRect, on screen: NSScreen) {
        guard let r = normalized(frame, on: screen),
              settings.freeformFrame.map({ !approxEqual($0, r, tol: 0.005) }) ?? true else { return }
        settings.freeformFrame = r
    }

    // MARK: Snapping

    private func snap(_ win: AXUIElement, frame: CGRect, screen: NSScreen, direction: Command) {
        // Very close to a preset (nudged by hand or by the app): snap to that preset.
        if let near = nearPreset(frame, direction: direction, screen: screen),
           abs(near - settings.currentSize) > 0.001 { settings.currentSize = near }
        var size = settings.currentSize
        // At Full a snap is the whole screen, so the arrow would do nothing: snap to half instead
        // (or the closest smaller size), and the toggle takes it from there.
        if size >= 0.999, settings.snapSize < 0.999 {
            size = settings.snapSize
            settings.currentSize = size
        }
        var target = keepCross(rect(for: direction, in: screen, size: size), from: frame, direction: direction, screen: screen)
        // A custom-size window keeps its own width (height for top/bottom): only the edge changes.
        let custom = customRatio(frame, direction: direction, screen: screen) != nil
        if custom { target = keepAxis(target, from: frame, direction: direction, screen: screen) }
        // Moving across from the opposite edge stops in the middle first: bottom → middle → top,
        // left → center → right.
        if size < 0.999,
           isAnchored(frame, to: direction.opposite, in: screen), !isAnchored(frame, to: direction, in: screen) {
            let axis = Self.axis(of: direction)
            apply(win, middleRect(target, axis: axis, in: screen), command: .center, screen: screen,
                  hud: "\(middleName(axis)) \(custom ? "Custom" : Settings.label(for: size))")
            lastMiddle = axis
            return
        }
        let repeated = approxEqual(frame, target)
            || (sameWindow(win, lastWindow) && lastCommand == direction && approxEqual(frame, lastFrame))

        guard repeated else {
            apply(win, target, command: direction, screen: screen,
                  hud: custom ? "\(directionName(direction)) Custom" : hudText(direction, size))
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
            // No display that way: stay put. Only the size toggle changes the size.
        case .nothing:
            break
        }
        // Stayed put, but the arrow still says which side the toggle should resize next
        // (a corner window snapped right and then down toggles its height).
        lastWindow = win
        lastCommand = direction
        lastFrame = frame
        lastMiddle = nil
    }

    private func cycleSize() {
        guard let win = focusedWindow(), let frame = frame(of: win) else {
            showHUD("Size \(Settings.label(for: settings.advanceSize()))", command: .left, on: NSScreen.main)
            return
        }
        let screen = screen(containing: frame)
        let full = usableNoGap(screen)
        let same = sameWindow(win, lastWindow) && approxEqual(frame, lastFrame)
        let kept = same ? lastMiddle : nil
        // Just snapped to an edge and not moved since: keep resizing that snap, even at Full.
        let keptSnap = same && (lastCommand?.isSnap ?? false)

        // Centered (on both axes, or in a middle stop on one): scale width and height together
        // around the center, keeping the shape.
        let middle = kept ?? (keptSnap ? nil : (isCentered(frame, in: screen) ? .center : middleAxis(frame, in: screen)))
        if middle != nil {
            if kept != .center { centerAspect = frame.width / max(frame.height, 1) }
            let aspect = centerAspect
            let a = usable(screen)
            step(win, frame: frame, ratio: { max($0.width / full.width, $0.height / full.height) }, middle: .center) { size, custom in
                if let c = custom {   // the window's own size, exactly, around the center
                    let w = min(c.width, a.width), h = min(c.height, a.height)
                    return (CGRect(x: a.midX - w / 2, y: a.midY - h / 2, width: w, height: h).integral, .center, "Center Custom")
                }
                return (size >= 0.999 ? a : self.centeredRect(scale: size, aspect: aspect, in: screen),
                        .center, size >= 0.999 ? "Full" : "Center \(Settings.label(for: size))")
            }
            return
        }
        // An edge snap (or a window near an edge): change its size along the snap axis.
        let dir: Command
        if sameWindow(win, lastWindow), let c = lastCommand, c.isSnap,
           same || isAnchored(frame, to: c, in: screen) {
            dir = c
        } else {
            dir = inferSnapDirection(frame, screen: screen) ?? nearestEdge(frame, in: screen)
        }
        let horizontal = dir == .left || dir == .right
        step(win, frame: frame, ratio: { horizontal ? $0.width / full.width : $0.height / full.height }, middle: nil) { size, custom in
            (self.keepCross(self.rect(for: dir, in: screen, size: size), from: frame, direction: dir, screen: screen),
             dir, custom != nil ? "\(self.directionName(dir)) Custom" : self.hudText(dir, size))
        }
    }

    /// The smallest size the focused window has refused to go below, learned when an app keeps a
    /// minimum size, so the toggle turns around there instead of asking for it again.
    private var minWindow: AXUIElement?
    private var minSize = CGSize.zero

    /// One toggle step from the window's own size `own` (a near-preset counts as that preset),
    /// up to Full and back down. `place` gives the frame, command and HUD text for a size.
    /// Each window's own (non-preset) size, the extra "Custom" stop in its toggle loop. Only replaced
    /// when the toggle finds the window at another non-preset size (resized by hand, say).
    private var customSizes: [(win: AXUIElement, size: CGSize)] = []

    private func customSize(of win: AXUIElement) -> CGSize? {
        customSizes.first { sameWindow($0.win, win) }?.size
    }

    private func setCustomSize(_ size: CGSize, of win: AXUIElement) {
        customSizes.removeAll { sameWindow($0.win, win) }
        customSizes.append((win, size))
        if customSizes.count > 30 { customSizes.removeFirst() }
    }

    private func step(_ win: AXUIElement, frame: CGRect, ratio: (CGSize) -> Double, middle: Command?,
                      place: (Double, CGSize?) -> (CGRect, Command, String)) {
        let own = ratio(frame.size)
        let isPreset = own >= 0.97 || settings.enabledSizes.contains { abs($0 - own) < Self.presetTolerance }
        // Not at a preset, and not just where we put it (an app clamping to its minimum): this is
        // the window's own size, its Custom stop from now on.
        let ours = sameWindow(win, lastWindow) && approxEqual(frame, lastFrame)
        if !isPreset, !ours { setCustomSize(frame.size, of: win) }
        let custom = customSize(of: win)
        var extra = custom.map(ratio)
        if let e = extra, e >= 0.97 || settings.enabledSizes.contains(where: { abs($0 - e) < Self.presetTolerance }) { extra = nil }
        let start = own >= 0.97 ? 1.0
            : settings.enabledSizes.first { abs($0 - own) < Self.presetTolerance }
            ?? extra.flatMap { abs($0 - own) < Self.presetTolerance ? $0 : nil } ?? own
        if !sameWindow(win, minWindow) { minWindow = win; minSize = .zero }
        func at(_ size: Double) -> (CGRect, Command, String) {
            let isCustom = extra.map { abs($0 - size) < 0.0001 } ?? false
            return place(size, isCustom ? custom : nil)
        }
        let presetBefore = settings.currentSize
        var size = settings.advanceSize(from: start, extra: extra)
        var (r, cmd, hud) = at(size)
        // Smaller than this window allows: turn around now rather than spend a press on a refusal.
        // (A few percent under is fine: the app just rounds up to its minimum.)
        if r.width < minSize.width * 0.92 || r.height < minSize.height * 0.92 {
            settings.sizeGrowing = !(size > start)
            size = settings.advanceSize(from: start, extra: extra)
            (r, cmd, hud) = at(size)
        }
        apply(win, r, command: cmd, screen: screen(containing: frame), hud: hud)
        lastMiddle = middle
        // The Custom stop belongs to this window: new snaps elsewhere keep using a preset.
        if let e = extra, abs(e - size) < 0.0001 { settings.currentSize = presetBefore }
        // Refused (the app kept a minimum or maximum size): remember a minimum, and head the other
        // way on the next press. Never retried in the same press: apps that resize late would
        // apply the refusal after the retry and undo it.
        let got = lastFrame
        let shrinkRefused = got.width > r.width + 12 || got.height > r.height + 12
        let growRefused = got.width < r.width - 12 || got.height < r.height - 12
        if shrinkRefused {
            minSize = CGSize(width: max(minSize.width, got.width > r.width + 12 ? got.width : 0),
                             height: max(minSize.height, got.height > r.height + 12 ? got.height : 0))
        }
        if shrinkRefused || growRefused { settings.sizeGrowing = !(size > start) }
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

    /// True when the window hugs the snap edge for `dir` (at any height or width across),
    /// without filling the whole screen (that's a maximize, not a snap).
    private func isAnchored(_ f: CGRect, to dir: Command, in screen: NSScreen) -> Bool {
        let full = rect(for: dir, in: screen, size: 1)
        let tol: CGFloat = 24
        let fullWidth = abs(f.minX - full.minX) < tol && abs(f.maxX - full.maxX) < tol
        let fullHeight = abs(f.minY - full.minY) < tol && abs(f.maxY - full.maxY) < tol
        switch dir {
        case .left: return abs(f.minX - full.minX) < tol && !fullWidth
        case .right: return abs(f.maxX - full.maxX) < tol && !fullWidth
        case .top: return abs(f.minY - full.minY) < tol && !fullHeight
        case .bottom: return abs(f.maxY - full.maxY) < tol && !fullHeight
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

    /// The window's size along the snap axis as a fraction of the screen, when it isn't a preset.
    private func customRatio(_ f: CGRect, direction: Command, screen: NSScreen) -> Double? {
        let full = usableNoGap(screen)
        let ratio: Double
        switch direction {
        case .left, .right: ratio = f.width / full.width
        case .top, .bottom: ratio = f.height / full.height
        default: return nil
        }
        if ratio >= 0.97 { return nil }
        return settings.enabledSizes.contains(where: { abs($0 - ratio) < Self.presetTolerance }) ? nil : ratio
    }

    /// How far (as a fraction of the screen) a window can be off a preset and still count as it.
    static let presetTolerance = 0.03

    /// The preset the window's size along the snap axis is very close to, if any.
    private func nearPreset(_ f: CGRect, direction: Command, screen: NSScreen) -> Double? {
        let full = usableNoGap(screen)
        let ratio: Double
        switch direction {
        case .left, .right: ratio = f.width / full.width
        case .top, .bottom: ratio = f.height / full.height
        default: return nil
        }
        // Spanning the axis (e.g. a left half snapped up) says nothing about the size: keep the setting.
        guard ratio < 0.97, let p = settings.enabledSizes.min(by: { abs($0 - ratio) < abs($1 - ratio) }),
              abs(p - ratio) < Self.presetTolerance else { return nil }
        return p
    }

    /// Give `r` the window's own size along the snap axis, still pinned to the snap edge.
    private func keepAxis(_ r: CGRect, from f: CGRect, direction: Command, screen: NSScreen) -> CGRect {
        let a = usable(screen)
        var r = r
        switch direction {
        case .left: r.size.width = min(f.width, a.width)
        case .right: r.size.width = min(f.width, a.width); r.origin.x = a.maxX - r.width
        case .top: r.size.height = min(f.height, a.height)
        case .bottom: r.size.height = min(f.height, a.height); r.origin.y = a.maxY - r.height
        default: break
        }
        return r.integral
    }

    /// Keep the window's own height and vertical position on left/right snaps (width and horizontal
    /// position on top/bottom), clamped to the usable area; only the snap axis changes.
    private func keepCross(_ r: CGRect, from f: CGRect, direction: Command, screen: NSScreen) -> CGRect {
        let a = usable(screen)
        var r = r
        switch direction {
        case .left, .right:
            r.size.height = min(f.height, a.height)
            r.origin.y = min(max(f.minY, a.minY), a.maxY - r.height)
        case .top, .bottom:
            r.size.width = min(f.width, a.width)
            r.origin.x = min(max(f.minX, a.minX), a.maxX - r.width)
        default: break
        }
        return r.integral
    }

    /// The snap that measures size along `dir`'s axis: .top for top/bottom, .left for left/right.
    private static func axis(of dir: Command) -> Command { dir == .top || dir == .bottom ? .top : .left }

    private func middleName(_ axis: Command) -> String { axis == .top ? "Middle" : "Center" }

    /// `r` (a snap along `axis`) moved to the middle of the usable area along that axis.
    private func middleRect(_ r: CGRect, axis: Command, in screen: NSScreen) -> CGRect {
        let a = usable(screen)
        var m = r
        if axis == .top { m.origin.y = a.midY - r.height / 2 } else { m.origin.x = a.midX - r.width / 2 }
        return m.integral
    }

    /// Centered on both axes, smaller than the screen both ways, touching no edge.
    private func isCentered(_ f: CGRect, in screen: NSScreen) -> Bool {
        let full = usableNoGap(screen), a = usable(screen)
        return f.width < full.width * 0.97 && f.height < full.height * 0.97
            && abs(f.midX - a.midX) < 24 && abs(f.midY - a.midY) < 24
            && ![Command.left, .right, .top, .bottom].contains { isAnchored(f, to: $0, in: screen) }
    }

    /// The biggest rect of shape `aspect` fitting in `scale` of the usable area, centered.
    private func centeredRect(scale: Double, aspect: CGFloat, in screen: NSScreen) -> CGRect {
        let a = usable(screen)
        var w = a.width * scale, h = w / aspect
        if h > a.height * scale { h = a.height * scale; w = h * aspect }
        return CGRect(x: a.midX - w / 2, y: a.midY - h / 2, width: w, height: h).integral
    }

    /// The axis along which the window sits in the middle without touching either edge, if any.
    /// A window spanning that axis (a left half, say, is centred vertically) doesn't count.
    private func middleAxis(_ f: CGRect, in screen: NSScreen) -> Command? {
        let full = usableNoGap(screen), a = usable(screen)
        // Touching any edge makes it a snap that kept its own size across, not a middle.
        if [Command.left, .right, .top, .bottom].contains(where: { isAnchored(f, to: $0, in: screen) }) { return nil }
        if f.height < full.height * 0.97, abs(f.midY - a.midY) < 24,
           !isAnchored(f, to: .top, in: screen), !isAnchored(f, to: .bottom, in: screen) { return .top }
        if f.width < full.width * 0.97, abs(f.midX - a.midX) < 24,
           !isAnchored(f, to: .left, in: screen), !isAnchored(f, to: .right, in: screen) { return .left }
        return nil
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
        // Finder reports its desktop as the focused window when no Finder window is in front;
        // only take real windows so we don't try to snap the desktop.
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var value: CFTypeRef?, role: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axApp, attr as CFString, &value) == .success,
                  let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() else { continue }
            let win = v as! AXUIElement
            AXUIElementCopyAttributeValue(win, kAXRoleAttribute as CFString, &role)
            if (role as? String) == kAXWindowRole as String { return win }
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

    private func setFrame(_ win: AXUIElement, _ r: CGRect, command: Command) {
        // Some apps animate every AX change when "enhanced user interface" is on; turn it off briefly.
        var pid: pid_t = 0
        AXUIElementGetPid(win, &pid)
        let app = AXUIElementCreateApplication(pid)
        let enhanced = "AXEnhancedUserInterface" as CFString
        var wasEnhanced: CFTypeRef?
        AXUIElementCopyAttributeValue(app, enhanced, &wasEnhanced)
        let restore = (wasEnhanced as? Bool) == true
        if restore { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanFalse) }

        var size = r.size
        let sizeVal = AXValueCreate(.cgSize, &size)!
        // Centered windows grow and shrink around their middle: when growing, move first so the new size
        // isn't clipped at the screen edge; then re-center on whatever size the app accepted.
        if command == .center {
            let cur = frame(of: win)?.size ?? r.size
            var origin = r.origin
            if r.width > cur.width + 1 || r.height > cur.height + 1 {
                AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
            }
            AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, sizeVal)
            var pos = anchoredOrigin(r, size: frame(of: win)?.size ?? r.size, command: command)
            AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &pos)!)
            if restore { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanTrue) }
            return
        }
        // size → position → size: handles moving between displays of different sizes.
        AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, sizeVal)
        // Growing a window: move to the target's own origin first so there is room, since
        // from the old origin macOS clamps the new size to the screen edge. Skipped for windows that
        // can't be resized (or already refused a size), so they don't jump across and back.
        var settable: DarwinBoolean = false
        AXUIElementIsAttributeSettable(win, kAXSizeAttribute as CFString, &settable)
        let curFrame = frame(of: win) ?? r
        let cur = curFrame.size
        // Only along an axis that grows, and not one where this app already refused to grow
        // (fixed width, say): a window that merely kept a minimum size must still get room to grow,
        // or growing at the right/bottom edge is clipped by the screen and the toggle gets stuck.
        let same = sameWindow(win, lastWindow)
        let growX = r.width > cur.width + 1 && !(same && growRefusedW)
        let growY = r.height > cur.height + 1 && !(same && growRefusedH)
        if settable.boolValue, growX || growY {
            var origin = CGPoint(x: growX ? r.minX : curFrame.minX, y: growY ? r.minY : curFrame.minY)
            AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
            AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, sizeVal)
        }
        // Apps with a fixed or minimum size refuse part of it: position using the size they accepted,
        // so right/bottom snaps stay on their edge instead of jumping across and back.
        var pos = anchoredOrigin(r, size: frame(of: win)?.size ?? r.size, command: command)
        AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &pos)!)

        if restore { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanTrue) }
    }

    private func anchoredOrigin(_ r: CGRect, size: CGSize, command: Command) -> CGPoint {
        switch command {
        case .right: return CGPoint(x: r.maxX - size.width, y: r.minY)
        case .bottom: return CGPoint(x: r.minX, y: r.maxY - size.height)
        case .center: return CGPoint(x: (r.midX - size.width / 2).rounded(), y: (r.midY - size.height / 2).rounded())
        default: return r.origin
        }
    }

    /// Returns true when the app kept the window's size unchanged along the snap axis (nothing visibly resized).
    @discardableResult
    private func apply(_ win: AXUIElement, _ r: CGRect, command: Command, screen: NSScreen, hud: String) -> Bool {
        let before = frame(of: win)
        lastMiddle = nil
        // Show the new layout in the menu bar the moment the key goes down, before the (slower) resize;
        // the checks below correct it if the app refuses the size.
        if command.isSnap || command == .maximize { update(command, nil) }
        setFrame(win, r, command: command)
        var actual = settledFrame(of: win, target: r)
        // If the final size still differs (the last size set can change it), re-pin to the snap edge.
        let fixed = anchoredOrigin(r, size: actual.size, command: command)
        if (command == .right || command == .bottom),
           abs(fixed.x - actual.minX) > 2 || abs(fixed.y - actual.minY) > 2 {
            var p = fixed
            AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
            actual = frame(of: win) ?? CGRect(origin: fixed, size: actual.size)
        }
        lastWindow = win
        lastCommand = command
        lastFrame = actual

        // The app refused the size (fixed or minimum width/height): show where the window really is
        // instead of a size it didn't take, so the icon and HUD don't claim something that didn't happen.
        let limit = sizeLimit(target: r, actual: actual, command: command)
        lastLimited = limit != nil
        growRefusedW = actual.width < r.width - 12
        growRefusedH = actual.height < r.height - 12
        if let limit {
            setFreeform(actual, on: screen)
            let name = directionName(command)
            let image = normalized(actual, on: screen).map { SnapIcon.image(frame: $0, canvas: SnapIcon.hudSize) }
            showHUD("\(name) · fixed \(limit)", image: image ?? SnapIcon.image(command, size: settings.currentSize,
                                                                                    canvas: SnapIcon.hudSize), on: screen)
            guard let before else { return false }
            switch limit {
            case "width": return abs(before.width - actual.width) < 2
            case "height": return abs(before.height - actual.height) < 2
            default: return abs(before.width - actual.width) < 2 && abs(before.height - actual.height) < 2
            }
        }

        if command.isSnap || command == .maximize {
            update(command, nil)
        } else {
            setFreeform(actual, on: screen)   // centered / moved windows keep their own size
        }
        showHUD(hud, command: command, on: screen)
        return false
    }

    /// Some apps (Electron ones like Slack or Claude) resize a moment after being asked. Wait briefly
    /// for the frame to reach the target before judging, or a size they do accept looks refused.
    private func settledFrame(of win: AXUIElement, target r: CGRect) -> CGRect {
        var actual = frame(of: win) ?? r
        let deadline = Date().addingTimeInterval(0.2)
        while !approxEqual(actual, r, tol: 4), Date() < deadline {
            usleep(15_000)
            actual = frame(of: win) ?? r
        }
        return actual
    }

    /// "width", "height" or "size" when the app didn't take the snap's size along the axis that matters.
    /// The tolerance allows for apps that round to a grid (terminals) without calling that a refusal.
    private func sizeLimit(target r: CGRect, actual a: CGRect, command: Command) -> String? {
        let w = abs(a.width - r.width) > max(8, r.width * 0.02)
        let h = abs(a.height - r.height) > max(8, r.height * 0.02)
        switch command {
        case .left, .right: return w ? "width" : nil
        case .top, .bottom: return h ? "height" : nil
        case .maximize: return w && h ? "size" : w ? "width" : h ? "height" : nil
        default: return nil
        }
    }

    private func sameWindow(_ a: AXUIElement?, _ b: AXUIElement?) -> Bool {
        guard let a, let b else { return false }
        return CFEqual(a, b)
    }

    // MARK: HUD

    private func hudText(_ dir: Command, _ size: Double) -> String {
        if size >= 0.999 { return "Full" }   // a full-size snap fills the screen whatever the direction
        return "\(directionName(dir)) \(Settings.label(for: size))"
    }

    private func directionName(_ dir: Command) -> String {
        switch dir {
        case .left: return "Left"
        case .right: return "Right"
        case .top: return "Top"
        case .bottom: return "Bottom"
        default: return dir.title
        }
    }

    private func showHUD(_ text: String, command: Command, on screen: NSScreen?) {
        showHUD(text, image: SnapIcon.image(command, size: settings.currentSize, canvas: SnapIcon.hudSize), on: screen)
    }

    private func showHUD(_ text: String, image: NSImage, on screen: NSScreen?) {
        guard settings.showHUD, let screen else { return }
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
