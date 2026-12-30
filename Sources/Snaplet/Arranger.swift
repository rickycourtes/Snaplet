import CoreGraphics

/// Works out one layout for a set of windows: the maths behind Auto Arrange, with no AppKit or
/// Accessibility in it. All rects are in AX space (top-left origin, y down).
///
/// Every way of splitting the screen into columns of stacked windows, and into rows of side-by-side
/// windows, is tried. Space is shared out within each window's size limits, and the result that fills
/// the screen with the best-proportioned windows wins.
enum Arranger {
    struct Item {
        /// Where the window is now. Windows prefer the slot closest to them.
        var current: CGRect
        var minSize = CGSize(width: 1, height: 1)
        var maxSize = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
    }

    /// Past this many windows only the even splits are tried, to keep it instant.
    private static let exhaustiveLimit = 9

    /// A frame for each item, in the same order. `items[0]` is the main (focused) window.
    static func arrange(_ items: [Item], in area: CGRect, gap: CGFloat) -> [CGRect] {
        let n = items.count
        guard n > 0, area.width > 0, area.height > 0 else { return items.map(\.current) }

        var ranked: [(plan: Plan, order: [Int], score: Double)] = []
        for counts in splits(of: n) {
            for rows in [false, true] {
                for plan in Plan.variants(counts: counts, rows: rows) {
                    let order = initialOrder(items, plan, area)
                    ranked.append((plan, order, score(items, frames(items, plan, order, area, gap), area) + plan.penalty))
                }
            }
        }
        ranked.sort { $0.score < $1.score }

        // Which window goes in which slot matters as much as the split: try swaps on the best candidates.
        var best: (frames: [CGRect], score: Double)?
        for candidate in ranked.prefix(n <= 6 ? ranked.count : 40) {
            var order = candidate.order, s = candidate.score
            var improved = n > 1, passes = 0
            while improved, passes < 4 {
                improved = false
                passes += 1
                for i in 0..<(n - 1) {
                    for j in (i + 1)..<n {
                        order.swapAt(i, j)
                        let t = score(items, frames(items, candidate.plan, order, area, gap), area) + candidate.plan.penalty
                        if t < s - 1e-9 { s = t; improved = true } else { order.swapAt(i, j) }
                    }
                }
            }
            if best == nil || s < best!.score - 1e-9 {
                best = (frames(items, candidate.plan, order, area, gap), s)
            }
        }
        return best?.frames ?? items.map(\.current)
    }

    /// Tightens each item's size limits wherever its window took a different size than it was given.
    static func learn(_ items: inout [Item], targets: [CGRect], actual: [CGRect]) {
        for i in items.indices {
            for side in [\CGSize.width, \CGSize.height] {
                let want = targets[i].size[keyPath: side], got = actual[i].size[keyPath: side]
                // A few points short is a terminal rounding to its character grid. Bigger is always a minimum.
                let slack = max(12, want * 0.02)
                if got > want + 2 {
                    items[i].minSize[keyPath: side] = max(got, items[i].minSize[keyPath: side])
                    items[i].maxSize[keyPath: side] = max(got, items[i].maxSize[keyPath: side])
                } else if got < want - slack {
                    items[i].maxSize[keyPath: side] = max(min(got, items[i].maxSize[keyPath: side]), items[i].minSize[keyPath: side])
                }
            }
        }
    }

    /// Where a window that took `size` instead of its slot's goes: centered in the slot, kept inside `area`.
    static func settle(_ size: CGSize, in slot: CGRect, area: CGRect) -> CGRect {
        let x = (slot.midX - size.width / 2).rounded(), y = (slot.midY - size.height / 2).rounded()
        return CGRect(x: max(area.minX, min(x, area.maxX - size.width)),
                      y: max(area.minY, min(y, area.maxY - size.height)), width: size.width, height: size.height)
    }

    /// Whether any two frames overlap or sit closer together than `gap` (give or take 2 points of rounding).
    static func crowded(_ frames: [CGRect], gap: CGFloat) -> Bool {
        frames.indices.contains { i in
            frames[(i + 1)...].contains { b in
                let a = frames[i]
                let apart = max(b.minX - a.maxX, a.minX - b.maxX, b.minY - a.maxY, a.minY - b.maxY)
                return apart < gap - 2
            }
        }
    }

    // MARK: Candidates

    /// A split of the screen into lanes (columns, or rows when `rows` is set) holding `counts` windows each.
    private struct Plan {
        let counts: [Int]
        let rows: Bool
        let weights: [CGFloat]

        /// A clean grid beats an uneven one that is only slightly better proportioned.
        var penalty: Double { Set(counts).count > 1 ? 0.12 : 0 }

        static func variants(counts: [Int], rows: Bool) -> [Plan] {
            let even = counts.map { _ in CGFloat(1) }
            guard counts.count > 1 else { return [Plan(counts: counts, rows: rows, weights: even)] }
            var all = [even]
            if Set(counts).count > 1 {
                all.append(counts.map { CGFloat($0) })            // every window the same area
                all.append(counts.map { CGFloat($0).squareRoot() }) // halfway between the two
            }
            // A lone window in the first or last lane can be the hero, a bit wider than the rest.
            for lane in Set([0, counts.count - 1]) where counts[lane] == 1 {
                var w = even
                w[lane] = 1.25
                all.append(w)
            }
            return all.map { Plan(counts: counts, rows: rows, weights: $0) }
        }
    }

    private static func splits(of n: Int) -> [[Int]] {
        guard n <= exhaustiveLimit else {
            return (1...n).map { lanes in
                (0..<lanes).map { n / lanes + ($0 >= lanes - n % lanes ? 1 : 0) }
            }
        }
        var out: [[Int]] = []
        for mask in 0..<(1 << (n - 1)) {
            var counts = [1]
            for bit in 0..<(n - 1) {
                if mask & (1 << bit) != 0 { counts.append(1) } else { counts[counts.count - 1] += 1 }
            }
            out.append(counts)
        }
        return out
    }

    /// Slot → window. Each slot takes the nearest window still free.
    private static func initialOrder(_ items: [Item], _ plan: Plan, _ area: CGRect) -> [Int] {
        let free = Array(repeating: Item(current: .zero), count: items.count)
        let slots = frames(free, plan, Array(items.indices), area, 0)
        var left = Array(items.indices)
        return slots.map { slot in
            let k = left.indices.min { distance(items[left[$0]].current, slot) < distance(items[left[$1]].current, slot) }!
            return left.remove(at: k)
        }
    }

    private static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        hypot(a.midX - b.midX, a.midY - b.midY)
    }

    // MARK: Packing

    private static func frames(_ items: [Item], _ plan: Plan, _ order: [Int], _ area: CGRect, _ gap: CGFloat) -> [CGRect] {
        // Work as columns; rows are the same thing with x and y swapped.
        let rows = plan.rows
        func flip(_ s: CGSize) -> CGSize { rows ? CGSize(width: s.height, height: s.width) : s }
        let box = rows ? CGRect(x: area.minY, y: area.minX, width: area.height, height: area.width) : area

        var lanes: [[Int]] = [], next = 0
        for c in plan.counts {
            lanes.append(Array(order[next..<(next + c)]))
            next += c
        }
        let mins = lanes.map { lane in lane.map { flip(items[$0].minSize).width }.max()! }
        let maxs = lanes.indices.map { i in max(mins[i], lanes[i].map { flip(items[$0].maxSize).width }.max()!) }
        let across = share(box.minX, box.width, gap, weights: plan.weights, mins: mins, maxs: maxs)

        var out = Array(repeating: CGRect.zero, count: items.count)
        for (lane, x) in zip(lanes, across) {
            let down = share(box.minY, box.height, gap, weights: lane.map { _ in 1 },
                             mins: lane.map { flip(items[$0].minSize).height },
                             maxs: lane.map { flip(items[$0].maxSize).height })
            for (index, y) in zip(lane, down) {
                // A window that can't be as wide as its lane sits in the middle of it.
                let it = items[index]
                let w = min(max(x.length, flip(it.minSize).width), flip(it.maxSize).width, box.width)
                var left = x.start + ((x.length - w) / 2).rounded()
                left = max(box.minX, min(left, box.maxX - w))
                out[index] = rows ? CGRect(x: y.start, y: left, width: y.length, height: w)
                                  : CGRect(x: left, y: y.start, width: w, height: y.length)
            }
        }
        return out
    }

    /// Divides `length` (from `start`, with `gap` between parts) in proportion to `weights`, keeping each part
    /// between its min and max. Parts that all hit their max are centered together; parts whose mins don't
    /// fit are spread evenly and overlap as little as possible.
    static func share(_ start: CGFloat, _ length: CGFloat, _ gap: CGFloat,
                      weights: [CGFloat], mins: [CGFloat], maxs: [CGFloat]) -> [(start: CGFloat, length: CGFloat)] {
        let n = weights.count
        let room = max(1, length - gap * CGFloat(n - 1))
        let lo = mins.map { min($0, length) }
        let hi = zip(maxs, lo).map { max(min($0, length), $1) }

        var sizes: [CGFloat]
        if lo.reduce(0, +) >= room {
            sizes = lo
        } else if hi.reduce(0, +) <= room {
            sizes = hi
        } else {
            var a: CGFloat = 0, b = length / weights.min()!
            for _ in 0..<40 {
                let m = (a + b) / 2
                let total = (0..<n).reduce(CGFloat(0)) { $0 + min(max(m * weights[$1], lo[$1]), hi[$1]) }
                if total < room { a = m } else { b = m }
            }
            sizes = (0..<n).map { min(max(a * weights[$0], lo[$0]), hi[$0]) }
        }

        let used = sizes.reduce(0, +) + gap * CGFloat(n - 1)
        if used > length + 0.5, n > 1 {
            let step = 1 / CGFloat(n - 1)
            return sizes.indices.map { i in
                let size = sizes[i].rounded()
                return ((start + (length - size) * CGFloat(i) * step).rounded(), size)
            }
        }
        // Round the edges, not the sizes, so neighbours stay exactly `gap` apart and the last one ends flush.
        var edge = start + max(0, (length - used) / 2)
        return sizes.map { size in
            let from = edge.rounded(), to = (edge + size).rounded()
            edge += size + gap
            return (from, to - from)
        }
    }

    // MARK: Scoring (lower is better)

    private static func score(_ items: [Item], _ frames: [CGRect], _ area: CGRect) -> Double {
        let n = frames.count
        let total = Double(area.width * area.height)
        var covered = 0.0, overlap = 0.0, shape = 0.0, travel = 0.0
        var smallest = Double.infinity, largest = 0.0
        for i in 0..<n {
            let f = frames[i], a = Double(f.width * f.height)
            covered += a
            smallest = min(smallest, a)
            largest = max(largest, a)
            for j in (i + 1)..<n {
                let x = f.intersection(frames[j])
                if !x.isNull { overlap += Double(x.width * x.height) }
            }
            // Anything from a near-square to a 16:10 window looks right; thin strips get expensive fast.
            let off = max(0, abs(log(Double(f.width / max(f.height, 1)) / 1.25)) - log(1.35))
            shape += off * off
            travel += Double(distance(f, items[i].current))
        }
        let main = Double(frames[0].width * frames[0].height)
        var s = 0.0
        // Never trade an overlap for nicer proportions: it is only for windows that can't fit otherwise.
        if overlap > 0 { s += 20 + overlap / total * 1000 }
        s += max(0, 1 - (covered - overlap) / total) * 8
        s += shape / Double(n) * 4
        s += log(largest / max(smallest, 1)) * 0.35
        s += (largest / max(main, 1) - 1) * 1.5
        s += travel / Double(n) / Double(hypot(area.width, area.height)) * 0.25
        s += Double((frames[0].midX - area.minX) / area.width + (frames[0].midY - area.minY) / area.height) * 0.12
        return s
    }
}
