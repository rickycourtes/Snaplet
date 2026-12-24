import AppKit
import ApplicationServices

/// Moves/resizes the frontmost window through the Accessibility API.
/// All rects here are in "AX space": origin at the top-left of the primary display, y grows downward.
final class WindowManager {
    static let shared = WindowManager()

    private var settings: Settings { .shared }

    /// Which way each window's toggle is heading (up to the biggest size, then back down), with the
    /// size it left the window at. If the window is no longer at that size (resized by hand, maximized,
    /// centered, or another app's window took focus) the memory is stale and the toggle starts growing.
    /// `ratio` is the size the window really took; `logical` is the size the toggle counts it at: the one
    /// asked for, unless the app refused it. A slow app that is still resizing when the next press comes
    /// then can't make the toggle repeat a size.
    private var directions: [(win: AXUIElement, axis: Layout.Axis, growing: Bool, ratio: Double, logical: Double)] = []

    /// The edge each window last sat on, only needed once it spans a whole axis and its position
    /// no longer says which side to shrink back to.
    private var anchors: [(win: AXUIElement, axis: Layout.Axis, anchor: Layout.Anchor)] = []

    /// Size limits Auto Arrange has seen each window enforce, for the next time it's arranged.
    private var limits: [(win: AXUIElement, item: Arranger.Item)] = []

    /// Windows known to have a locked aspect ratio, or (nil) known to be free of one. macOS doesn't say,
    /// so it is learned from what a window does when it's resized.
    private var shapes: [(win: AXUIElement, lock: AspectLock?)] = []

    // MARK: Entry point

    func perform(_ cmd: Command) { serialized { self.run(cmd) } }

    /// Commands run one at a time. One that arrives while an animation is playing is queued and
    /// cuts that animation short, so a burst of presses never waits for each animation to finish.
    private(set) var busy = false
    private var queue: [() -> Void] = []
    /// Where an interrupted animation was heading. The next command works from this stop point
    /// (not the half-way frame the window is caught at) but animates from where the window is.
    private var stop: (win: AXUIElement, frame: CGRect)?

    /// Glides speed up with the pace of the presses: about as long as the gap since the last press,
    /// from `minGlide` up to the full `animationDuration` for a press after a pause.
    private var lastPress = Date.distantPast
    private var glide = WindowManager.animationDuration
    private static let minGlide = 0.2

    private func serialized(_ work: @escaping () -> Void) {
        let now = Date()
        glide = min(Self.animationDuration, max(Self.minGlide, now.timeIntervalSince(lastPress) * 1.5))
        lastPress = now
        queue.append(work)
        guard !busy else { return }
        busy = true
        while !queue.isEmpty { queue.removeFirst()() }
        busy = false
        stop = nil
    }

    private func run(_ cmd: Command) {
        if cmd == .autoArrange { return autoArrange() }
        guard let (win, frame, screen) = target() else { return }
        switch cmd {
        case .left: move(win, frame, screen, to: .left, command: cmd)
        case .right: move(win, frame, screen, to: .right, command: cmd)
        case .top: move(win, frame, screen, to: .top, command: cmd)
        case .bottom: move(win, frame, screen, to: .bottom, command: cmd)
        case .maximize:
            rememberAnchors(win, frame, on: screen)
            let area = layout(screen).area
            let actual = setFrame(win, area) { $0.centered(in: area) }
            finish(actual, on: screen, hud: "Maximize")
        case .center: center(win, frame, screen)
        case .cycleSize: toggle(win, frame, screen, .width)
        case .cycleHeight: toggle(win, frame, screen, .height)
        case .nextDisplay: moveToNextDisplay(win, frame: frame, from: screen)
        case .autoArrange: break
        }
    }

    /// A size picked from the menu.
    func setSize(_ size: Double, _ axis: Layout.Axis) {
        serialized {
            guard let (win, frame, screen) = self.target() else { return }
            self.resize(win, frame, screen, axis, to: size)
        }
    }

    private func target() -> (AXUIElement, CGRect, NSScreen)? {
        guard AXIsProcessTrusted() else {
            Permissions.promptForAccessibility()
            return nil
        }
        guard let win = focusedWindow(), let frame = frame(of: win) else {
            NSSound.beep()
            return nil
        }
        var logical = frame
        if let s = stop, CFEqual(s.win, win) { logical = s.frame }
        stop = nil
        return (win, logical, screen(containing: logical))
    }

    /// Match the menu bar icon to where the focused window really is.
    func syncFromFocusedWindow() {
        guard !busy else { return }
        // Without permission, or with Snaplet itself in front, there is no window to act on.
        guard AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            LayoutWatcher.shared.watchWindow(nil)
            settings.show(nil)
            return
        }
        // No window left (last one closed, app quit, only the desktop): show an empty screen.
        guard let win = focusedWindow(), let frame = frame(of: win) else {
            LayoutWatcher.shared.watchWindow(nil)
            settings.show(nil)
            return
        }
        LayoutWatcher.shared.watchWindow(win)
        show(frame, on: screen(containing: frame))
    }

    /// Cheap per-frame update while a window is being dragged: re-reads only the tracked window's frame
    /// (no focus lookup, which can briefly come back empty mid-drag and make the icon vanish).
    /// Returns false if the window can't be read, so the caller can fall back to a full sync.
    @discardableResult
    func syncFast(_ win: AXUIElement) -> Bool {
        guard !busy, let frame = frame(of: win) else { return false }
        show(frame, on: screen(containing: frame))
        return true
    }

    private func show(_ frame: CGRect, on screen: NSScreen) {
        let l = layout(screen), a = l.visible
        let drawn = CGRect(x: (frame.minX - a.minX) / a.width, y: (frame.minY - a.minY) / a.height,
                           width: frame.width / a.width, height: frame.height / a.height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        settings.show(drawn.isNull ? nil : WindowShape(frame: drawn, width: l.ratio(frame, .width),
                                                       height: l.ratio(frame, .height)))
    }

    // MARK: Moving (never changes the size)

    private func move(_ win: AXUIElement, _ frame: CGRect, _ screen: NSScreen, to edge: Layout.Edge, command: Command) {
        let target = layout(screen).moved(frame, to: edge)
        // An arrow also says which side to shrink back to, for a window spanning that whole axis.
        let axis: Layout.Axis = edge == .left || edge == .right ? .width : .height
        remember(win, axis, edge == .left || edge == .top ? .start : .end)

        if settings.middleStops, let middle = layout(screen).middleStop(frame, toward: edge) {
            remember(win, axis, .middle)
            finish(place(win, middle, from: frame), on: screen, hud: axis == .width ? "Center" : "Middle")
            return
        }

        // Already there: carry on to the display in that direction, if asked to.
        if approxEqual(frame, target), settings.repeatBehavior == .moveToDisplay,
           let next = adjacentScreen(from: screen, direction: command) {
            // Like Windows: Left when already on the left edge → right edge of the display to the left.
            let opposite: Layout.Edge
            switch edge {
            case .left: opposite = .right
            case .right: opposite = .left
            case .top: opposite = .bottom
            case .bottom: opposite = .top
            }
            let actual = transfer(win, frame, from: layout(screen), to: layout(next)) { self.layout(next).moved($0, to: opposite) }
            finish(actual, on: next, hud: command.shortTitle)
            return
        }
        finish(place(win, target, from: frame), on: screen, hud: command.shortTitle)
    }

    private func center(_ win: AXUIElement, _ frame: CGRect, _ screen: NSScreen) {
        let l = layout(screen)
        // A maximized window is already in the middle: bring it down to ⅔ each way. One with a locked
        // aspect ratio is maximized once it's as big as fits.
        let biggest = lock(of: win)?.centered(in: l.area)
        if l.isFull(frame, .width) && l.isFull(frame, .height) || biggest.map({ approxEqual($0, frame) }) == true {
            var r = l.resized(frame, .width, to: 2.0 / 3.0, anchor: .middle)
            r = l.resized(r, .height, to: 2.0 / 3.0, anchor: .middle)
            let target = l.centered(r)
            let actual = setFrame(win, target) { $0.centered(in: target) }
            finish(place(win, l.centered(actual), from: actual), on: screen, hud: "Center ⅔")
        } else {
            finish(place(win, l.centered(frame), from: frame), on: screen, hud: "Center")
        }
        forget(win)
    }

    private func moveToNextDisplay(_ win: AXUIElement, frame: CGRect, from screen: NSScreen) {
        let screens = NSScreen.screens.sorted {
            $0.frame.minX != $1.frame.minX ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY
        }
        guard screens.count > 1, let idx = screens.firstIndex(of: screen) else { NSSound.beep(); return }
        let next = (idx + 1) % screens.count
        let actual = transfer(win, frame, from: layout(screen), to: layout(screens[next])) { $0 }
        finish(actual, on: screens[next], hud: "Display \(next + 1)")
    }

    /// Carries a window over to another display, where `adjust` says exactly where it goes.
    private func transfer(_ win: AXUIElement, _ frame: CGRect, from: Layout, to: Layout, adjust: (CGRect) -> CGRect) -> CGRect {
        let there = adjust(from.transferred(frame, to: to))
        if there.size == frame.size { return place(win, there, from: frame) }
        return setFrame(win, there) { adjust(from.transferred(frame, to: to, lock: $0)) }
    }

    // MARK: Sizing (the two toggles and the menu)

    private func toggle(_ win: AXUIElement, _ frame: CGRect, _ screen: NSScreen, _ axis: Layout.Axis) {
        let current = layout(screen).ratio(frame, axis)
        var growing = true, logical = current
        if let d = directions.first(where: { CFEqual($0.win, win) && $0.axis == axis }),
           abs(d.ratio - current) < Layout.tolerance || abs(d.logical - current) < Layout.tolerance {
            growing = d.growing
            logical = d.logical
        }
        let next = Layout.nextSize(after: logical, in: settings.enabledSizes, growing: growing)
        resize(win, frame, screen, axis, to: next, from: logical)
    }

    private func resize(_ win: AXUIElement, _ frame: CGRect, _ screen: NSScreen, _ axis: Layout.Axis, to size: Double, from logical: Double? = nil) {
        let l = layout(screen)
        let current = logical ?? l.ratio(frame, axis)
        let anchor: Layout.Anchor
        if let seen = l.anchor(frame, axis) {
            anchor = seen
            remember(win, axis, seen)
        } else {
            anchor = anchors.first { CFEqual($0.win, win) && $0.axis == axis }?.anchor ?? .middle
        }
        let target = l.resized(frame, axis, to: size, anchor: anchor)
        // With a locked aspect ratio the other side changes too, so it needs an edge to stay on as well.
        let other: Layout.Axis = axis == .width ? .height : .width
        let otherAnchor = l.anchor(frame, other) ?? anchors.first { CFEqual($0.win, win) && $0.axis == other }?.anchor ?? .middle
        func anchored(_ size: CGSize) -> CGRect {
            CGRect(x: l.origin(length: size.width, anchor: axis == .width ? anchor : otherAnchor, old: frame, .width),
                   y: l.origin(length: size.height, anchor: axis == .height ? anchor : otherAnchor, old: frame, .height),
                   width: size.width, height: size.height)
        }
        var actual = setFrame(win, target) { lock in
            // The side asked for gets its size and the other follows, as far as the screen allows.
            anchored(lock.fitting(CGSize(width: axis == .width ? target.width : l.area.width,
                                         height: axis == .height ? target.height : l.area.height)))
        }
        let locked = lock(of: win) != nil
        // Only now: until the resize, the edge remembered from before is the one to use.
        if locked, let seen = l.anchor(frame, other) { remember(win, other, seen) }

        let wanted = axis == .width ? target.width : target.height
        let got = axis == .width ? actual.width : actual.height
        // Apps with a fixed or minimum size refuse part of it: keep the window on its edge at the
        // size it accepted, and head the other way on the next press.
        let refused = abs(got - wanted) > max(12, wanted * 0.02)
        let heading = refused ? !(size > current) : size > current
        let o = l.origin(length: got, anchor: anchor, old: target, axis)
        var fixed = actual
        if locked {
            fixed = anchored(actual.size)
        } else if axis == .width { fixed.origin.x = o } else { fixed.origin.y = o }
        if !approxEqual(fixed, actual, tol: 2) { actual = place(win, fixed, from: actual) }

        directions.removeAll { CFEqual($0.win, win) && $0.axis == axis }
        let took = l.ratio(actual, axis)
        directions.append((win, axis, heading, took, refused ? took : size))
        if directions.count > 60 { directions.removeFirst() }

        let name = axis == .width ? "Width" : "Height"
        // A refused size still went as far as the app allows toward it: say which size, and why it
        // stopped short (Claude, for one, won't go under 400pt tall, more than ½ on a laptop screen).
        let limit = got > wanted ? "app minimum" : locked ? "locked ratio" : "app maximum"
        finish(actual, on: screen, hud: "\(name) \(Settings.label(for: size))" + (refused ? " · \(limit)" : ""))
    }

    private func rememberAnchors(_ win: AXUIElement, _ frame: CGRect, on screen: NSScreen) {
        for axis in [Layout.Axis.width, .height] {
            if let a = layout(screen).anchor(frame, axis) { remember(win, axis, a) }
        }
    }

    private func remember(_ win: AXUIElement, _ axis: Layout.Axis, _ anchor: Layout.Anchor) {
        anchors.removeAll { CFEqual($0.win, win) && $0.axis == axis }
        anchors.append((win, axis, anchor))
        if anchors.count > 60 { anchors.removeFirst() }
    }

    private func forget(_ win: AXUIElement) { anchors.removeAll { CFEqual($0.win, win) } }

    // MARK: Screens

    private var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// Convert a Cocoa (bottom-left origin) rect into AX space.
    private func toAX(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    private func layout(_ screen: NSScreen) -> Layout {
        Layout(visible: toAX(screen.visibleFrame), gap: settings.gap)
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
        // The frontmost app decides. If it answers and has no real window (Finder showing only the
        // desktop, an app with every window closed), there is no window: don't borrow another app's.
        // Only when it can't be asked (busy, or refusing) fall back to what the system says has focus.
        var pids: [pid_t] = []
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier { pids.append(front) }
        let system = AXUIElementCreateSystemWide()
        var focusedApp: CFTypeRef?
        if AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &focusedApp) == .success,
           let v = focusedApp, CFGetTypeID(v) == AXUIElementGetTypeID() {
            var pid: pid_t = 0
            AXUIElementGetPid(v as! AXUIElement, &pid)
            if pid != 0, !pids.contains(pid) { pids.append(pid) }
        }
        let me = ProcessInfo.processInfo.processIdentifier
        for pid in pids where pid != me {
            // Keyboard focus is the truth: if the focused element belongs to no real window (the desktop
            // was clicked, a menu bar item is open), there is no window, whatever else the app lists.
            switch focusedElementWindow(pid) {
            case .window(let win): return win
            case .none: return nil
            case .unknown: break
            }
            if let win = window(ofPID: pid) { return win }
            if answers(pid) { return nil }
        }
        return nil
    }

    private enum FocusWindow { case window(AXUIElement), none, unknown }

    private func focusedElementWindow(_ pid: pid_t) -> FocusWindow {
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.5)
        var el: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedUIElementAttribute as CFString, &el) == .success,
              let e = el, CFGetTypeID(e) == AXUIElementGetTypeID() else { return .unknown }
        // With no control focused, some apps (Minecraft and other games) report the window itself,
        // which has no "window it belongs to" to ask for.
        if isRealWindow(e as! AXUIElement) { return .window(e as! AXUIElement) }
        var win: CFTypeRef?
        if AXUIElementCopyAttributeValue(e as! AXUIElement, kAXWindowAttribute as CFString, &win) == .success,
           let w = win, CFGetTypeID(w) == AXUIElementGetTypeID(), isRealWindow(w as! AXUIElement) {
            return .window(w as! AXUIElement)
        }
        return .none
    }

    /// Whether the app responds to Accessibility queries at all (so "no window" can be believed).
    private func answers(_ pid: pid_t) -> Bool {
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.5)
        var list: CFTypeRef?
        return AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &list) == .success
    }

    private func isRealWindow(_ win: AXUIElement) -> Bool {
        var role: CFTypeRef?, minimized: CFTypeRef?
        AXUIElementCopyAttributeValue(win, kAXRoleAttribute as CFString, &role)
        AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &minimized)
        // Finder reports its desktop as a non-window; only take real windows.
        guard (role as? String) == kAXWindowRole as String, (minimized as? Bool) != true else { return false }
        return isOnScreen(win)
    }

    /// A screen's frame in the Accessibility coordinate space (origin top-left of the main screen).
    private func screenFrameTopLeft(_ s: NSScreen) -> CGRect {
        let main = NSScreen.screens.first?.frame.height ?? s.frame.height
        return CGRect(x: s.frame.minX, y: main - s.frame.maxY, width: s.frame.width, height: s.frame.height)
    }

    /// A window that is hidden, minimized to the Dock or on another Space isn't on screen, so it is no
    /// window to act on, even if the app still lists it.
    private func isOnScreen(_ win: AXUIElement) -> Bool {
        var pid: pid_t = 0
        AXUIElementGetPid(win, &pid)
        guard let f = frame(of: win), f.width > 1, f.height > 1 else { return true }
        // Hidden windows (click the wallpaper to reveal the desktop) slide off, leaving a sliver on screen.
        let screens = NSScreen.screens.map { screenFrameTopLeft($0) }
        let visible = screens.map { $0.intersection(f) }.filter { !$0.isNull }.reduce(0) { $0 + $1.width * $1.height }
        if !screens.isEmpty, visible < f.width * f.height * 0.5 { return false }
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return true }
        return info.contains { e in
            guard (e[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (e[kCGWindowLayer as String] as? Int) == 0,
                  let d = e[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: d) else { return false }
            return approxEqual(f, b, tol: 4)
        }
    }

    private func window(ofPID pid: pid_t) -> AXUIElement? {
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.5)
        // Finder keeps a "main" window after the desktop is clicked: only its focused window counts.
        let isFinder = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.finder"
        for attempt in 0..<3 {
            for attr in isFinder ? [kAXFocusedWindowAttribute] : [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
                var value: CFTypeRef?
                guard AXUIElementCopyAttributeValue(axApp, attr as CFString, &value) == .success,
                      let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() else { continue }
                let win = v as! AXUIElement
                if isRealWindow(win) { return win }
            }
            // Some apps (web/Electron ones) report no focused or main window; use their front-most
            // window from the window list instead.
            var list: CFTypeRef?
            if !isFinder, AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &list) == .success,
               let wins = list as? [AXUIElement] {
                let real = wins.filter(isRealWindow)
                if let top = topmostWindow(of: real, pid: pid) ?? real.first { return top }
            }
            if attempt < 2 { usleep(40_000) }
        }
        return nil
    }

    /// Of `wins`, the one highest in the on-screen stacking order for `pid`.
    private func topmostWindow(of wins: [AXUIElement], pid: pid_t) -> AXUIElement? {
        guard wins.count > 1,
              let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let frames = wins.map { frame(of: $0) }
        for entry in info where (entry[kCGWindowOwnerPID as String] as? pid_t) == pid
            && (entry[kCGWindowLayer as String] as? Int) == 0 {
            guard let d = entry[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: d) else { continue }
            if let i = frames.firstIndex(where: { $0.map { approxEqual($0, b, tol: 4) } ?? false }) { return wins[i] }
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

    // MARK: Setting frames

    /// Moves a window to `r`, setting its size only if `r`'s differs from `old`'s.
    private func place(_ win: AXUIElement, _ r: CGRect, from old: CGRect) -> CGRect {
        if abs(r.width - old.width) > 1 || abs(r.height - old.height) > 1 { return setFrame(win, r) }
        var cut = false
        withoutAnimation(win) {
            // A move only changes the position, so each step is one clean update with no wobble.
            if settings.animate { cut = !animate(win, from: frame(of: win) ?? old, to: r) }
            if !cut { setPosition(win, r.origin) }
        }
        if cut { stop = (win, r); return r }
        return frame(of: win) ?? r
    }

    private func setFrame(_ win: AXUIElement, _ r: CGRect) -> CGRect {
        var cut = false
        withoutAnimation(win) {
            if settings.animate, let from = frame(of: win) { cut = !animate(win, from: from, to: r) }
            if cut { return }
            // Already exactly there (the animation got it): setting it again only makes some apps re-layout.
            if let f = frame(of: win), approxEqual(f, r, tol: 1) { return }
            var size = r.size
            let value = AXValueCreate(.cgSize, &size)!
            // size → position → size: macOS clamps a size that would run off the screen from the old
            // position, so move before asking again. Windows that can't resize just move.
            AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, value)
            setPosition(win, r.origin)
            AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, value)
        }
        if cut { stop = (win, r); return r }
        return settledFrame(of: win, target: r)
    }

    /// Takes a window to `target` or, if its aspect ratio is locked, to the frame `fit` works out for that
    /// shape. The first resize of such a window is how the lock is found, so only that one takes two goes.
    private func setFrame(_ win: AXUIElement, _ target: CGRect, fit: (AspectLock) -> CGRect) -> CGRect {
        if let lock = lock(of: win) { return setFrame(win, fit(lock)) }
        let known = shapes.contains { CFEqual($0.win, win) }
        let before = frame(of: win)
        let actual = setFrame(win, target)
        // A glide cut short by another press says nothing about what the app accepts.
        guard !known, stop == nil, let before else { return actual }

        if learnShape(win, from: before.size, asked: target.size, got: actual.size) {
            return lock(of: win).map { setFrame(win, fit($0)) } ?? actual
        }
        // It didn't change at all: a fixed or smallest size, or a locked ratio that ignores a change to
        // one side only. Asking for the same shape at another size tells them apart.
        guard sameSize(before.size, actual.size), canResize(win), before.height > 60 else { return actual }
        let guess = fit(AspectLock(ratio: before.width / before.height))
        guard abs(guess.width - before.width) > 8, abs(guess.height - before.height) > 8 else { return actual }
        let probed = setFrame(win, guess)
        if stop != nil { return probed }
        if let lock = AspectLock(from: before.size, to: probed.size) {
            rememberShape(win, lock)
            let fitted = fit(lock)
            return approxEqual(fitted, probed, tol: 2) ? probed : setFrame(win, fitted)
        }
        // Only one side gave way, so it isn't locked. Put it back, and don't try this window again.
        if !sameSize(before.size, probed.size) { rememberShape(win, nil) }
        return setFrame(win, actual)
    }

    /// Works out from one resize whether the window's aspect ratio is locked. True if it is.
    private func learnShape(_ win: AXUIElement, from: CGSize, asked: CGSize, got: CGSize) -> Bool {
        let accepted = abs(got.width - asked.width) <= 12 && abs(got.height - asked.height) <= 12
        if !accepted, let lock = AspectLock(from: from, to: got) {
            rememberShape(win, lock)
            return true
        }
        // One side changed without the other: it's free. (Changing neither, or both as asked, proves nothing.)
        let dw = abs(got.width - from.width), dh = abs(got.height - from.height)
        if (dw > 8 && dh <= 2) || (dh > 8 && dw <= 2) { rememberShape(win, nil) }
        return false
    }

    private func rememberShape(_ win: AXUIElement, _ lock: AspectLock?) {
        shapes.removeAll { CFEqual($0.win, win) }
        shapes.append((win, lock))
        if shapes.count > 120 { shapes.removeFirst() }
    }

    /// The window's locked shape, if it is known to have one. Forgotten once the window no longer has that
    /// shape (the app switched to another view), to be learned again.
    private func lock(of win: AXUIElement) -> AspectLock? {
        guard let lock = shapes.first(where: { CFEqual($0.win, win) })?.lock else { return nil }
        if let f = frame(of: win), !lock.matches(f.size) {
            shapes.removeAll { CFEqual($0.win, win) }
            return nil
        }
        return lock
    }

    private func sameSize(_ a: CGSize, _ b: CGSize) -> Bool {
        abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
    }

    private func canResize(_ win: AXUIElement) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(win, kAXSizeAttribute as CFString, &settable) != .success || settable.boolValue
    }

    /// How long a resize animates for.
    static let animationDuration = 0.4

    /// CSS `cubic-bezier(0.25, 1, 0.5, 1)`: progress (0…1) at time `t` (0…1).
    static func ease(_ t: Double) -> Double {
        let (x1, y1, x2, y2) = (0.25, 1.0, 0.5, 1.0)
        func bezier(_ s: Double, _ p1: Double, _ p2: Double) -> Double {
            3 * (1 - s) * (1 - s) * s * p1 + 3 * (1 - s) * s * s * p2 + s * s * s
        }
        // Find the curve parameter whose x is t (x rises monotonically, so bisection is safe), then take its y.
        var lo = 0.0, hi = 1.0
        for _ in 0..<30 {
            let mid = (lo + hi) / 2
            if bezier(mid, x1, x2) < t { lo = mid } else { hi = mid }
        }
        return bezier((lo + hi) / 2, y1, y2)
    }

    /// Steps the window from `a` towards `b` along `ease`; the caller sets the exact frame after.
    /// Time-based, so a slow app gets fewer steps but never a longer animation.
    ///
    /// macOS only takes a window's position and size as two separate changes, so every step shows a
    /// half-done frame in between. To keep that wobble small, each step sets only what changed, and
    /// when both changed it picks the order whose in-between frame is closest to the step's frame.
    /// Steps are paced to the display's rate so the app has a frame to redraw before the next one.
    /// Returns false if a queued command cut it short.
    @discardableResult
    private func animate(_ win: AXUIElement, from a: CGRect, to b: CGRect) -> Bool {
        guard !approxEqual(a, b, tol: 2) else { return true }
        let bounds = toAX(screen(containing: b).frame)
        let interval = 1.0 / 60
        let start = Date()
        var current = a
        for step in 1... {
            if !queue.isEmpty { return false }
            let t = Date().timeIntervalSince(start) / glide
            if t >= 1 { break }
            let e = CGFloat(Self.ease(t))
            func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { (x + (y - x) * e).rounded() }
            let next = CGRect(x: mix(a.minX, b.minX), y: mix(a.minY, b.minY),
                              width: mix(a.width, b.width), height: mix(a.height, b.height))
            self.step(win, from: current, to: next, within: bounds)
            current = next
            // The menu bar icon glides with the window.
            show(next, on: screen(containing: next))

            // Wait for the next frame while serving the run loop, so a key press can queue up.
            let due = start.addingTimeInterval(Double(step) * interval)
            while queue.isEmpty, due.timeIntervalSinceNow > 0 {
                // Hotkeys arrive as Carbon events, which only the app's own event loop delivers.
                if let event = NSApp.nextEvent(matching: .any, until: due, inMode: .default, dequeue: true) {
                    NSApp.sendEvent(event)
                }
                RunLoop.current.run(mode: .default, before: Date())
            }
        }
        return queue.isEmpty
    }

    /// One animation step from `current` to `next`, sending only what changed.
    private func step(_ win: AXUIElement, from current: CGRect, to next: CGRect, within bounds: CGRect) {
        let moves = next.origin != current.origin, resizes = next.size != current.size
        if moves && resizes {
            // In-between frames: moved but old size, or resized but old position.
            let moveFirst = CGRect(origin: next.origin, size: current.size)
            let sizeFirst = CGRect(origin: current.origin, size: next.size)
            func off(_ r: CGRect) -> CGFloat {
                max(abs(r.minX - next.minX), abs(r.maxX - next.maxX), abs(r.minY - next.minY), abs(r.maxY - next.maxY))
            }
            // Resizing first from the old position may run off the screen, where macOS clamps it.
            if bounds.contains(sizeFirst), off(sizeFirst) < off(moveFirst) {
                setSize(win, next.size); setPosition(win, next.origin)
            } else {
                setPosition(win, next.origin); setSize(win, next.size)
            }
        } else if moves {
            setPosition(win, next.origin)
        } else if resizes {
            setSize(win, next.size)
        }
    }

    private func setSize(_ win: AXUIElement, _ size: CGSize) {
        var s = size
        AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!)
    }

    private func setPosition(_ win: AXUIElement, _ origin: CGPoint) {
        var p = origin
        AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
    }

    /// Some apps animate every AX change when "enhanced user interface" is on; turn it off briefly.
    private func withoutAnimation(_ win: AXUIElement, _ change: () -> Void) {
        withoutAnimation([win], change)
    }

    /// The setting is per app, so it's switched once for each app around the whole change: windows of
    /// one app moving together must not turn it back on under each other.
    private func withoutAnimation(_ wins: [AXUIElement], _ change: () -> Void) {
        let enhanced = "AXEnhancedUserInterface" as CFString
        var pids = Set<pid_t>()
        var restore: [AXUIElement] = []
        for win in wins {
            var pid: pid_t = 0
            AXUIElementGetPid(win, &pid)
            guard pids.insert(pid).inserted else { continue }
            let app = AXUIElementCreateApplication(pid)
            var was: CFTypeRef?
            AXUIElementCopyAttributeValue(app, enhanced, &was)
            guard (was as? Bool) == true else { continue }
            AXUIElementSetAttributeValue(app, enhanced, kCFBooleanFalse)
            restore.append(app)
        }
        change()
        for app in restore { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanTrue) }
    }

    /// Some apps (Electron ones like Slack or Claude) apply a resize a moment after being asked, and a
    /// burst of presses can leave them still catching up. Wait until the window has stopped changing,
    /// asking once more if it stopped somewhere other than the target, so the frame we judge (and the
    /// window the user is left with) is the final one, not a half-way frame the app then moves on from.
    private func settledFrame(of win: AXUIElement, target r: CGRect) -> CGRect {
        var actual = frame(of: win) ?? r
        let deadline = Date().addingTimeInterval(0.8)
        var still = 0, asked = false
        while Date() < deadline {
            if approxEqual(actual, r, tol: 2) && still >= 1 { break }
            usleep(30_000)
            let now = frame(of: win) ?? actual
            still = approxEqual(now, actual, tol: 1) ? still + 1 : 0
            actual = now
            if still >= 3, !approxEqual(actual, r, tol: 4) {
                if asked { break }   // it settled on its own size: the app's limit
                asked = true
                still = 0
                setSize(win, r.size); setPosition(win, r.origin); setSize(win, r.size)
                actual = frame(of: win) ?? actual
            }
        }
        return actual
    }

    // MARK: HUD

    private func finish(_ frame: CGRect, on screen: NSScreen, hud: String) {
        guard queue.isEmpty else { return }  // a newer command is about to replace this
        show(frame, on: screen)
        guard settings.showHUD, let shape = settings.window else { return }
        HUD.shared.show(hud, image: SnapIcon.image(frame: shape.frame, canvas: SnapIcon.hudSize), on: screen)
    }
}

enum Permissions {
    /// A grant made to an earlier build with a different signature still shows as ticked in System Settings
    /// but no longer matches this app, so AXIsProcessTrusted() stays false. Clear that stale entry, then ask
    /// again so macOS records one for the current signature. Only called while we are not trusted.
    static func repairAccessibility() {
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "com.rickycourtes.snaplet"]
        reset.standardOutput = FileHandle.nullDevice
        reset.standardError = FileHandle.nullDevice
        try? reset.run()
        reset.waitUntilExit()
        promptForAccessibility()
    }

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

// MARK: - Auto Arrange

extension WindowManager {
    private struct Candidate {
        let win: AXUIElement
        var item: Arranger.Item
    }

    /// Lays out every window on the active display (the focused window's, or the pointer's) in one go.
    ///
    /// The layout is decided once and the windows glide to it once. macOS doesn't say what a window's minimum
    /// or maximum size is, and finding out means visibly resizing it, so a limit is only learned when an app
    /// refuses its slot, and used from the next press on.
    func autoArrange(onlyPID: pid_t? = nil) {
        guard AXIsProcessTrusted() else { return Permissions.promptForAccessibility() }
        let focused = focusedWindow()
        let screen: NSScreen
        if let focused, let f = frame(of: focused) {
            screen = self.screen(containing: f)
        } else {
            let p = NSEvent.mouseLocation
            guard let s = NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? NSScreen.main else { return }
            screen = s
        }
        var found = arrangeable(on: screen, onlyPID: onlyPID)
        guard !found.isEmpty else { return NSSound.beep() }
        // The focused window is the main one; without one, the front-most.
        if let focused, let i = found.firstIndex(where: { CFEqual($0.win, focused) }) {
            found.insert(found.remove(at: i), at: 0)
        }

        let area = layout(screen).area
        let wins = found.map(\.win)
        var items = found.map { c -> Arranger.Item in
            var item = c.item
            if let known = limits.first(where: { CFEqual($0.win, c.win) }) {
                item.minSize = known.item.minSize
                item.maxSize = known.item.maxSize
            }
            return item
        }
        let slots = Arranger.arrange(items, in: area, gap: settings.gap)
        // A window with a locked aspect ratio takes as much of its slot as its shape can.
        var targets = zip(wins, slots).map { win, slot in lock(of: win)?.centered(in: slot) ?? slot }
        var actual = setFrames(wins, targets)
        // A glide cut short by another press says nothing about what the apps accept.
        if queue.isEmpty {
            // One found to be locked just now is scaled to fit its slot, before its size is taken for a limit.
            for (i, win) in wins.enumerated() where !shapes.contains(where: { CFEqual($0.win, win) }) {
                guard learnShape(win, from: found[i].item.current.size, asked: targets[i].size, got: actual[i].size),
                      let lock = lock(of: win) else { continue }
                targets[i] = lock.centered(in: slots[i])
                withoutAnimation(win) {
                    setSize(win, targets[i].size)
                    setPosition(win, targets[i].origin)
                    setSize(win, targets[i].size)
                }
                actual[i] = settledFrame(of: win, target: targets[i])
            }
            Arranger.learn(&items, targets: targets, actual: actual)
            limits.removeAll { known in wins.contains { CFEqual($0, known.win) } }
            limits += zip(wins, items).map { ($0, $1) }
            if limits.count > 120 { limits.removeFirst(limits.count - 120) }
        }

        // Whatever size each window ended up, center it in its slot and keep it on the screen.
        for i in wins.indices {
            let t = targets[i], a = actual[i]
            var o = CGPoint(x: (t.midX - a.width / 2).rounded(), y: (t.midY - a.height / 2).rounded())
            o.x = max(area.minX, min(o.x, area.maxX - a.width))
            o.y = max(area.minY, min(o.y, area.maxY - a.height))
            if abs(o.x - a.minX) > 1 || abs(o.y - a.minY) > 1 {
                withoutAnimation(wins[i]) { setPosition(wins[i], o) }
            }
            forget(wins[i])
            directions.removeAll { CFEqual($0.win, wins[i]) }
        }

        guard queue.isEmpty else { return }
        if let focused, let f = frame(of: focused) { show(f, on: screen) }
        if settings.showHUD {
            let n = wins.count
            HUD.shared.show(n == 1 ? "1 window" : "\(n) windows",
                            image: SnapIcon.image(.autoArrange, size: 0.5, canvas: SnapIcon.hudSize), on: screen)
        }
    }

    /// The ordinary windows visible on `screen`, front to back.
    private func arrangeable(on screen: NSScreen, onlyPID: pid_t?) -> [Candidate] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        var byPID: [pid_t: [(win: AXUIElement, frame: CGRect)]] = [:]
        var out: [Candidate] = []
        for entry in info where (entry[kCGWindowLayer as String] as? Int) == 0 {
            guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  onlyPID == nil || pid == onlyPID,
                  (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let d = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: d),
                  bounds.width >= 80, bounds.height >= 60 else { continue }
            if byPID[pid] == nil { byPID[pid] = standardWindows(of: pid) }
            // Each window on the list is matched once, so two windows with the same frame both count.
            guard let i = byPID[pid]!.firstIndex(where: { approxEqual($0.frame, bounds, tol: 4) }) else { continue }
            let (win, f) = byPID[pid]!.remove(at: i)
            guard self.screen(containing: f) == screen else { continue }
            var item = Arranger.Item(current: f)
            if !canResize(win) {
                item.minSize = f.size
                item.maxSize = f.size
            }
            out.append(Candidate(win: win, item: item))
        }
        return out
    }

    private func standardWindows(of pid: pid_t) -> [(win: AXUIElement, frame: CGRect)] {
        guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy != .prohibited, !app.isHidden
        else { return [] }
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.5)
        var list: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &list) == .success,
              let wins = list as? [AXUIElement] else { return [] }
        return wins.compactMap { win in
            func value(_ attr: String) -> CFTypeRef? {
                var v: CFTypeRef?
                AXUIElementCopyAttributeValue(win, attr as CFString, &v)
                return v
            }
            // Dialogs, palettes and picture-in-picture players stay where they are, as do full-screen windows.
            guard value(kAXRoleAttribute) as? String == kAXWindowRole as String,
                  value(kAXSubroleAttribute) as? String == kAXStandardWindowSubrole as String,
                  value(kAXMinimizedAttribute) as? Bool != true,
                  value(kAXModalAttribute) as? Bool != true,
                  value("AXFullScreen") as? Bool != true,
                  let f = frame(of: win) else { return nil }
            return (win, f)
        }
    }

    /// Takes all the windows to their frames at once and returns where each really ended up.
    /// Every window is driven from its own thread, so one slow app doesn't hold up the others.
    private func setFrames(_ wins: [AXUIElement], _ targets: [CGRect]) -> [CGRect] {
        let lock = NSLock()
        var hurry = false
        var actual = targets
        let animated = settings.animate, duration = Self.animationDuration
        let bounds = targets.map { toAX(screen(containing: $0).frame) }
        withoutAnimation(wins) {
            let group = DispatchGroup()
            for (i, win) in wins.enumerated() {
                let target = targets[i]
                DispatchQueue.global(qos: .userInteractive).async(group: group) {
                    let from = self.frame(of: win) ?? target
                    if animated, !self.approxEqual(from, target, tol: 2) {
                        let interval = 1.0 / 60
                        // Each window's clock starts once it's ready, so setup time isn't a jump.
                        let start = Date()
                        var current = from
                        while true {
                            // Wait for the next frame on a fixed clock, however long the last step took.
                            let frames = (Date().timeIntervalSince(start) / interval).rounded(.down) + 1
                            Thread.sleep(until: start.addingTimeInterval(frames * interval))
                            lock.lock(); let skip = hurry; lock.unlock()
                            let t = Date().timeIntervalSince(start) / duration
                            if t >= 1 || skip { break }
                            let e = CGFloat(Self.ease(t))
                            func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { (x + (y - x) * e).rounded() }
                            let next = CGRect(x: mix(from.minX, target.minX), y: mix(from.minY, target.minY),
                                              width: mix(from.width, target.width), height: mix(from.height, target.height))
                            self.step(win, from: current, to: next, within: bounds[i])
                            current = next
                        }
                    }
                    if let f = self.frame(of: win), self.approxEqual(f, target, tol: 1) { return }
                    self.setSize(win, target.size)
                    self.setPosition(win, target.origin)
                    self.setSize(win, target.size)
                    let landed = self.settledFrame(of: win, target: target)
                    lock.lock(); actual[i] = landed; lock.unlock()
                }
            }
            // Keep serving events while they move: a new shortcut press cuts the glide short.
            while group.wait(timeout: .now()) == .timedOut {
                if !queue.isEmpty { lock.lock(); hurry = true; lock.unlock() }
                let due = Date().addingTimeInterval(1.0 / 60)
                if let event = NSApp.nextEvent(matching: .any, until: due, inMode: .default, dequeue: true) {
                    NSApp.sendEvent(event)
                }
                RunLoop.current.run(mode: .default, before: Date())
            }
        }
        return actual
    }
}
