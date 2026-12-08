Snaplet is a macOS menu bar app in Swift that snaps the frontmost window with global
shortcuts, through the Accessibility (AX) API. Sources are in `Sources/Snaplet/`:
window maths in `Layout.swift`, moving and resizing windows in `WindowManager.swift`, settings, commands, sizes and
default hotkeys in `Settings.swift`, global hotkeys in `HotkeyManager.swift`.

Build with `swift build` (the app needs a GUI and Accessibility access, so don't
launch it). Check behaviour by reading the code and, where the maths is pure, by
reproducing it in a small script. "AX space" means origin at the top-left of the
primary display, y growing downward. "Usable area" is the screen's `visibleFrame`
(minus menu bar and Dock) in AX space.
