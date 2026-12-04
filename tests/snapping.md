# Snapping

Geometry lives in `rect(for:in:size:)` in `WindowManager.swift`. Use a usable area of
x 0, y 25, width 1440, height 875 unless a test says otherwise.

## frames

### left half with no gap

With gap 0, snapping left at size 1/2 gives x 0, y 25, width 720, height 875.

### right third with no gap

With gap 0, snapping right at size 1/3 gives a frame whose right edge is 1440 and whose width is 480 (±1 for rounding).

### bottom quarter with no gap

With gap 0, snapping bottom at size 1/4 gives a frame whose bottom edge is 900 and whose height is 219 (±1).

### gap between halves

With gap 10, the left half and right half frames are exactly 10 points apart, and each is 10 points from the outer screen edges.

### full size equals maximize

With any gap, snapping in any direction at size 1.0 gives the same frame as Maximize (`usable(_:)`), within 1 point.

## fixed-size windows

### right snap keeps a refused width on the right edge

When an app refuses the requested width on a right snap, the window's final origin is set so its right edge sits on the target's right edge (`anchoredOrigin`), not the target's left edge.

### toggling a fixed-width window does not advance the size

When the size toggle (`cycleSize`) is used on a window whose width didn't change, `settings.currentSize` ends unchanged.

## repeat press

### moves to the adjacent display by default

The default `repeatBehavior` is `moveToDisplay`. Pressing Left on a window already snapped left, with a display to the left, snaps it to the right side of that display at the same size.

### stays put when there is no display that way

With `moveToDisplay` and no display in that direction, a repeated snap leaves the window and `settings.currentSize` unchanged. Repeated arrow snaps never change the size; only the size toggle (`cycleSize`) does. `RepeatBehavior` has no `cycleSize` case.
