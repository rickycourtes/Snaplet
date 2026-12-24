# Snapping

Geometry lives in `Layout` in `Layout.swift`. Use a visible area of x 0, y 25, width 1440,
height 875 and gap 0 unless a test says otherwise.

## moving

### arrows keep the size

For every edge, `moved(_:to:)` returns a frame with the same width and height as its input.

### arrows change one axis

Moving left or right leaves y unchanged; moving top or bottom leaves x unchanged.

### center keeps the size

`centered` returns the same width and height, in the middle of `area`.

### middle stops are on by default

`Settings.middleStops` is true until turned off; a saved `false` is kept.

### middle stop from the opposite edge

`middleStop(_:toward: .right)` on a window against the left edge returns it centered horizontally, same size and y. From the center, or already on the right, it returns nil.

### middle stops only for small windows

`middleStop` returns nil for a window that, centered, would leave less than 20% of the screen free on each side along that axis (a 75% window goes straight from left to right), and a stop for one at ⅓ or ½ width. Up and down use the height the same way, so a window 60% of the screen tall still stops in the middle going up.

## sizing

### width toggle leaves height alone

`resized(_:.width,to:anchor:)` leaves y and height unchanged; `.height` leaves x and width unchanged.

### gap between halves

With gap 10, a left half and a right half are exactly 10 points apart, and each is 10 points from the outer edge.

### full fills the area

`resized` to 1.0 along both axes gives `area`, within 1 point.

### toggle goes up then back down

From 1/3 with sizes 1/3, 1/2, 2/3 and 1.0, repeated `nextSize` steps (growing = next > current) give 1/2, 2/3, 1, 2/3, 1/2, 1/3, 1/2.

### toggle direction is per window

`WindowManager` remembers the toggle direction and last size for each window and axis. A window that is no longer at that size (resized by hand, maximized, centered) starts growing again, and another window's presses never change it.

### toggle never repeats a size

A press that comes while an app is still resizing counts the window at the size last asked for (or the size an app actually took, if it refused), so the next press moves on to a different size.

### resizes settle before they are judged

After the last press, `settledFrame` waits until the window stops changing (up to 0.8 s), asking once more if it stopped off target, so an app that is still catching up is never left resizing after Snaplet has finished.

### refused size turns around

When an app refuses the requested size, `resize` in `WindowManager.swift` points that axis's toggle the other way.

## locked aspect ratios

### height leads and width follows

`Layout.fitted(1.742, in:)` with a limit of 1400×736 gives a height of 736 and a width of 1282.

### width decides only when it runs out

`Layout.fitted(1.742, in:)` with a limit of 800×1200 gives a width of 800 and a height of 459.

### a lock is learned from the answer

`Layout.lockedRatio(from:asked:got:)` for a 900×517 window asked for 1400×736 that became 1352×776 is about 1.742. It is nil when only one side changed, when the window took the size asked for, and for a terminal that ended up to 12 points short.

### the glide follows the real size

`glideLocked` reads the window's size back at every step and places the window by it, so a window on the right edge that refuses to get smaller never leaves that edge.

### both toggles set the height

In `WindowManager.swift`, `toggle` and `resize` use the height for a window with a known lock, whichever axis was asked for.

## repeat press

### moves to the adjacent display by default

The default `repeatBehavior` is `moveToDisplay`. Pressing Left on a window already on the left edge, with a display to the left, puts it on the right edge of that display at the same size.

### stays put when there is no display that way

With `moveToDisplay` and no display in that direction, a repeated arrow leaves the window unchanged.
