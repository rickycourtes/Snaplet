import AppKit

/// Draws a little "screen" with the filled area matching the real snap direction and size,
/// so ⅓ looks like a third and ⅔ like two thirds (SF Symbols only offer halves).
enum SnapIcon {
    static let menuSize = NSSize(width: 18, height: 13)
    static let hudSize = NSSize(width: 68, height: 48)

    /// Commands that have a geometric shape; others fall back to their SF Symbol.
    static func supports(_ cmd: Command) -> Bool { cmd.isSnap || cmd == .maximize || cmd == .center }

    static func image(_ cmd: Command, size: Double, canvas: NSSize = menuSize) -> NSImage {
        guard supports(cmd) else {
            let img = NSImage(systemSymbolName: cmd.symbol, accessibilityDescription: cmd.title) ?? NSImage()
            img.isTemplate = true
            return img
        }
        let img = render(canvas: canvas) { inner in
            var fill = inner
            switch cmd {
            case .left:
                fill.size.width = inner.width * size
            case .right:
                fill.size.width = inner.width * size
                fill.origin.x = inner.maxX - fill.width
            case .top:                                     // flipped: minY is the top
                fill.size.height = inner.height * size
            case .bottom:
                fill.size.height = inner.height * size
                fill.origin.y = inner.maxY - fill.height
            case .center:
                fill = inner.insetBy(dx: inner.width * 0.22, dy: inner.height * 0.2)
            default:
                break
            }
            return fill
        }
        img.accessibilityDescription = cmd.title
        return img
    }

    /// A window that isn't in any layout, drawn at its real position and size (`frame` is 0…1 of the screen, y down).
    static func image(frame: CGRect, canvas: NSSize = menuSize) -> NSImage {
        let img = render(canvas: canvas) { inner in
            var r = CGRect(x: inner.minX + frame.minX * inner.width, y: inner.minY + frame.minY * inner.height,
                           width: frame.width * inner.width, height: frame.height * inner.height)
            // Keep tiny windows visible, and inside the screen so they never overdraw the outline.
            r.size.width = max(r.width, 2); r.size.height = max(r.height, 2)
            r.origin.x = min(max(r.minX, inner.minX), inner.maxX - r.width)
            r.origin.y = min(max(r.minY, inner.minY), inner.maxY - r.height)
            return r
        }
        img.accessibilityDescription = "Window"
        return img
    }

    /// An empty screen, for when there's no window to show.
    static func emptyImage(canvas: NSSize = menuSize) -> NSImage {
        let img = render(canvas: canvas) { _ in .zero }
        img.accessibilityDescription = "No window"
        return img
    }

    private static func render(canvas: NSSize, fill makeFill: @escaping (NSRect) -> NSRect) -> NSImage {
        let img = NSImage(size: canvas, flipped: true) { rect in
            let s = rect.height / 13                     // scale relative to the menu-size design
            // Stroke and padding grow slower than the canvas so large icons stay light and the fill reads clearly.
            let lw = min(max(1.2, 1.4 * s), 2.5)
            let outer = rect.insetBy(dx: lw / 2 + 0.5, dy: lw / 2 + 0.5)
            let radius = min(2.6 * s, 7)

            let frame = NSBezierPath(roundedRect: outer, xRadius: radius, yRadius: radius)
            frame.lineWidth = lw
            NSColor.black.setStroke()
            frame.stroke()

            let pad = lw / 2 + min(1.3 * s, 3)
            let inner = outer.insetBy(dx: pad, dy: pad)
            // Snap to the half-point grid so a drag changes whole pixels instead of shimmering anti-aliased edges.
            func snap(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }
            var fill = makeFill(inner)
            fill = CGRect(x: snap(fill.minX), y: snap(fill.minY), width: snap(fill.width), height: snap(fill.height))
            guard fill.width > 0, fill.height > 0 else { return true }
            NSColor.black.setFill()
            // A corner radius larger than half the shape makes tiny fills draw as glitchy blobs.
            let r = min(max(0.8, radius - pad), fill.width / 2, fill.height / 2)
            NSBezierPath(roundedRect: fill, xRadius: r, yRadius: r).fill()
            return true
        }
        img.isTemplate = true
        return img
    }
}
