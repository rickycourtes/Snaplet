# Auto Arrange

The layout maths lives in `Arranger` in `Arranger.swift`, which only imports CoreGraphics and can be
compiled on its own with `swiftc`. Use an area of x 0, y 0, width 1512, height 920 and gap 0 unless a
test says otherwise. `items[0]` is the focused window.

## layouts

### two windows are halves

`arrange` with two unconstrained items returns two full-height frames side by side, each half the width.

### three windows are a main and a stack

Three unconstrained items give the first a full-height left half, and the other two stacked in the right half.

### four windows are quarters

Four unconstrained items give a 2×2 grid.

### eight windows are a clean grid

Eight unconstrained items give 4 columns of 2.

## restrictions

### a fixed size is kept

An item whose `minSize` and `maxSize` are both 320×460 gets a 320×460 frame, and no frames overlap.

### a minimum size is respected

With four items where the first has `minSize` 1000×500, its frame is at least that big and no frames overlap.

### limits are learned from what apps accept

`learn` given a target 600 wide and an actual frame 700 wide sets that item's `minSize.width` to 700, and
given an actual frame up to 12 points narrower than the target changes nothing.

### a refused size makes room at once

Two items in an area of x 20, y 45, width 1400, height 743 with gap 20: `arrange` gives each 690 wide. If the
second lands 720 wide, `settle` leaves the pair `crowded`; after `learn`, `arrange` gives 660 and 720, exactly
20 apart, and `crowded` is false.

### one glide per press

`autoArrange` in `WindowManager.swift` never resizes a window just to measure it. It calls `setFrames` once per
press, and again (3 times at most) only when the windows landed overlapping or closer than the gap. A size an app
refused is remembered for that window and used on the next press.

## wiring

### shortcut

`Hotkey.defaults[.autoArrange]` is ⌃⌥A, and saved shortcuts from older versions get it once if the keys are free.

### only ordinary windows on the active display

`arrangeable` in `WindowManager.swift` skips windows on other displays, minimized, full-screen and modal
windows, and anything whose subrole isn't `AXStandardWindow`.
