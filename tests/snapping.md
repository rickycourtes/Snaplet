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

## locked aspect ratio

`AspectLock` in `Layout.swift` is the shape of a window that only scales as a whole.

### height leads

`fitting` a 1.5 ratio in a 1440×875 box gives the full 875 height and a width of 1313 (rounded).

### a wide window fills the width instead

`fitting` a 2.0 ratio in a 1440×875 box gives 1440×720, never wider than the box.

### gap is respected

With gap 10, `centered(in: area)` stays inside `area`, touching two opposite sides of it.

### lock is learned from a resize

`AspectLock(from:to:)` for 900×600 → 1200×800 has ratio 1.5; for 900×600 → 1200×600 or 1200×900 it is nil. A 28 point title bar that doesn't scale is recognised: 900×628 → 1200×828 gives ratio 1.5 and chrome 28.

### ordinary windows are not affected

`setFrame(_:_:fit:)` in `WindowManager.swift` only uses `fit` for a window that kept its shape when asked for another; a window that takes the size asked for ends up exactly at `target`.

## repeat press

### moves to the adjacent display by default

The default `repeatBehavior` is `moveToDisplay`. Pressing Left on a window already on the left edge, with a display to the left, puts it on the right edge of that display at the same size.

### stays put when there is no display that way

With `moveToDisplay` and no display in that direction, a repeated arrow leaves the window unchanged.
