import CoreGraphics

/// The window maths, with no AppKit or Accessibility in it.
/// `visible` is a screen minus menu bar and Dock, in AX space (top-left origin, y down).
struct Layout {
    let visible: CGRect
    let gap: CGFloat

    enum Axis { case width, height }
    /// Where a window sits along one axis: on the left/top edge, on the right/bottom edge, or between.
    enum Anchor { case start, middle, end }

    /// How far (as a fraction) a window can be off a size and still count as it.
    static let tolerance = 0.03
    /// How close to an edge counts as touching it when resizing.
    static let edgeSlack: CGFloat = 24
    /// A middle stop only happens when the centered window leaves at least this fraction of the
    /// screen free on each side along that axis; otherwise it just leaves two useless strips.
    static let middleStopMinStrip: CGFloat = 0.2

    /// Where windows may go: the visible area inset by the gap.
    var area: CGRect { visible.insetBy(dx: gap, dy: gap) }

    private func span(_ r: CGRect, _ axis: Axis) -> (min: CGFloat, length: CGFloat) {
        axis == .width ? (r.minX, r.width) : (r.minY, r.height)
    }

    /// Points for a size along an axis; two halves end up `gap` apart, and 1.0 fills the area.
    func length(_ size: Double, _ axis: Axis) -> CGFloat {
        ((span(visible, axis).length - gap) * size - gap).rounded()
    }

    /// The window's size along an axis, as the fraction `length` would take.
    func ratio(_ f: CGRect, _ axis: Axis) -> Double {
        min(1, Double((span(f, axis).length + gap) / (span(visible, axis).length - gap)))
    }

    func isFull(_ f: CGRect, _ axis: Axis) -> Bool { ratio(f, axis) >= 1 - Self.tolerance }

    /// nil when the window spans the whole axis, so its position says nothing.
    func anchor(_ f: CGRect, _ axis: Axis) -> Anchor? {
        if isFull(f, axis) { return nil }
        let w = span(f, axis), a = span(area, axis)
        if abs(w.min - a.min) < Self.edgeSlack { return .start }
        if abs(w.min + w.length - a.min - a.length) < Self.edgeSlack { return .end }
        return .middle
    }

    /// Where a window of `length` goes after replacing `old`: same edge, or same midpoint, kept on screen.
    func origin(length: CGFloat, anchor: Anchor, old: CGRect, _ axis: Axis) -> CGFloat {
        let a = span(area, axis), o = span(old, axis)
        let end = a.min + a.length - length
        switch anchor {
        case .start: return a.min
        case .end: return end
        case .middle: return max(a.min, min(o.min + o.length / 2 - length / 2, end)).rounded()
        }
    }

    /// `f` with one side set to `size`; the other side and its position are untouched.
    func resized(_ f: CGRect, _ axis: Axis, to size: Double, anchor: Anchor) -> CGRect {
        let l = length(size, axis)
        let o = origin(length: l, anchor: anchor, old: f, axis)
        var r = f
        if axis == .width { r.origin.x = o; r.size.width = l } else { r.origin.y = o; r.size.height = l }
        return r
    }

    enum Edge { case left, right, top, bottom }

    /// `f` moved against an edge. Never changes the size.
    func moved(_ f: CGRect, to edge: Edge) -> CGRect {
        var r = f
        switch edge {
        case .left: r.origin.x = area.minX
        case .right: r.origin.x = area.maxX - f.width
        case .top: r.origin.y = area.minY
        case .bottom: r.origin.y = area.maxY - f.height
        }
        return r
    }

    /// With middle stops on, an arrow pressed from the opposite edge stops halfway first
    /// (left → center → right, bottom → middle → top), for a window that,
    /// centered, leaves `middleStopMinStrip` of the screen free on each side. nil when this press should go to the edge.
    func middleStop(_ f: CGRect, toward edge: Edge) -> CGRect? {
        let horizontal = edge == .left || edge == .right
        let axis: Axis = horizontal ? .width : .height
        let towardStart = edge == .left || edge == .top
        let w = span(f, axis), a = span(area, axis)
        guard (a.length - w.length) / 2 >= Self.middleStopMinStrip * span(visible, axis).length else { return nil }
        let atStart = abs(w.min - a.min) < Self.edgeSlack
        let atEnd = abs(w.min + w.length - a.min - a.length) < Self.edgeSlack
        guard towardStart ? (atEnd && !atStart) : (atStart && !atEnd) else { return nil }
        let middle = centered(f)
        var r = f
        if horizontal { r.origin.x = middle.minX } else { r.origin.y = middle.minY }
        return r
    }

    /// `f` in the middle of the screen. Never changes the size.
    func centered(_ f: CGRect) -> CGRect {
        CGRect(x: (area.midX - f.width / 2).rounded(), y: (area.midY - f.height / 2).rounded(),
               width: f.width, height: f.height)
    }

    /// `f` carried over from this screen to `other`, in the same relative place at the same size.
    /// Only a window too big for `other` is made smaller, to fit (keeping its shape if that is locked).
    func transferred(_ f: CGRect, to other: Layout, lock: AspectLock? = nil) -> CGRect {
        let from = area, to = other.area
        var w = min(f.width, to.width), h = min(f.height, to.height)
        if let lock, w < f.width || h < f.height {
            let size = lock.fitting(CGSize(width: w, height: h))
            w = size.width
            h = size.height
        }
        func place(_ offset: CGFloat, _ free: CGFloat) -> CGFloat {
            free > 1 ? max(0, min(offset / free, 1)) : 0.5
        }
        let x = to.minX + (to.width - w) * place(f.minX - from.minX, from.width - f.width)
        let y = to.minY + (to.height - h) * place(f.minY - from.minY, from.height - f.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
    }

    /// The next size from `current`, going up or down and turning around at either end.
    static func nextSize(after current: Double, in sizes: [Double], growing: Bool) -> Double {
        let list = sizes.sorted()
        let up = list.first { $0 > current + tolerance }, down = list.last { $0 < current - tolerance }
        return (growing ? up ?? down : down ?? up) ?? list.first ?? current
    }
}

/// The shape of a window whose app only lets it scale as a whole (many audio apps and video players):
/// its width always follows from its height.
struct AspectLock {
    /// Width over height of the part that scales.
    let ratio: CGFloat
    /// Height of a title bar that stays the same size while the rest scales.
    let chrome: CGFloat

    init(ratio: CGFloat, chrome: CGFloat = 0) {
        self.ratio = ratio
        self.chrome = chrome
    }

    /// Title bar heights to consider: none (or drawn by the app), and the standard macOS ones.
    private static let chromes: [CGFloat] = [0, 28, 32]

    /// The lock that explains a window going from size `a` to size `b`. nil if its shape changed, or if
    /// either side hardly did, which says nothing.
    init?(from a: CGSize, to b: CGSize) {
        guard min(a.width, a.height, b.width, b.height) > 60,
              abs(a.width - b.width) > 8, abs(a.height - b.height) > 8 else { return nil }
        // Take the ratio from the bigger of the two, where rounding matters least.
        let (big, small) = a.height > b.height ? (a, b) : (b, a)
        let fits = Self.chromes.map { AspectLock(ratio: big.width / (big.height - $0), chrome: $0) }
        let best = fits.min { $0.error(small) < $1.error(small) }!
        guard best.error(small) <= 2 * max(1, best.ratio) else { return nil }
        self = best
    }

    /// How many points wider or narrower `size` is than this shape at the same height.
    private func error(_ size: CGSize) -> CGFloat { abs((size.height - chrome) * ratio - size.width) }

    func matches(_ size: CGSize) -> Bool { error(size) <= 3 * max(1, ratio) }

    /// The biggest size of this shape inside `box`. Height leads: it takes all of the box's height and
    /// the width follows, unless that is too wide, and then the width is what fills the box.
    func fitting(_ box: CGSize) -> CGSize {
        let width = ((box.height - chrome) * ratio).rounded()
        if width <= box.width { return CGSize(width: width, height: box.height) }
        return CGSize(width: box.width, height: min(box.height, (box.width / ratio + chrome).rounded()))
    }

    /// `fitting`, in the middle of `box`.
    func centered(in box: CGRect) -> CGRect {
        let size = fitting(box.size)
        return CGRect(x: (box.midX - size.width / 2).rounded(), y: (box.midY - size.height / 2).rounded(),
                      width: size.width, height: size.height)
    }
}
