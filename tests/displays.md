# Displays

## next display wraps around

`moveToNextDisplay` orders screens left to right and moves the window from the last screen to the first.

## single display beeps

With `NSScreen.screens.count == 1`, `moveToNextDisplay` calls `NSSound.beep()` and returns without calling `apply`.

## free windows stay inside the destination

A window that isn't snapped keeps its relative position on the next display, and its final frame lies fully inside the destination's usable area, even when the destination is smaller.

## screen choice for windows spanning two displays

`screen(containing:)` picks the screen with the largest overlap with the window.
