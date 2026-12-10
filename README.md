# <sup><img src="assets/icon.svg" width="48" height="48" alt="" align="texttop"></sup>&nbsp; Snaplet

A tiny macOS menu bar app for snapping windows with keyboard shortcuts. Halves, thirds, quarters and more, across multiple displays.

<img src="assets/screenshot.webp" alt="Screenshot of Snaplet" width="720">

## Features

- **Snap left, right, top or bottom**, keeping the window's size
- **Toggle width or height** (½, ⅔, ⅓, ¾, ¼, 60%, 40%, Full). Pick which sizes the toggles cycle through, or pick one from the menu
- **Maximize**, **center**, and **move to the next display**
- **Repeat press**: press a snap again to move the window to the display in that direction, or do nothing
- **Custom shortcuts**: record any key combination in Settings
- **Window gaps**: optional spacing between windows and screen edges (0–40 pt)
- **On-screen indicator**: an optional small HUD confirms each action (off by default; turn it on in Settings → Appearance)
- **Smooth animation**: windows glide to their new place and size (turn it off in Settings → Appearance)
- **Menu bar icon** shows the focused window's layout at a glance
- Launch at login

## What's different

Most window managers snap every window to a fixed layout. Snaplet does one thing per shortcut.

- **Arrows only move.** The window goes to that edge at the size it already is; its position along the other axis stays.
- **Only the toggles resize.** ⌃⌥Space changes the width and ⌃⌥⇧Space the height, going up to Full and back down (⅓ → ½ → ⅔ → Full → ⅔ → …) from wherever the window is now. The Width and Height menus set a size directly. Hold a toggle to keep stepping.
- **Middle stops for small windows.** A window under 40% of the screen's width stops in the center on its way across: ⌃⌥→ from the left goes to the center, then the right (the same for up and down with height). Bigger windows go straight to the other edge, so on a laptop a half-width window never stops in the middle, while on a wide monitor most windows do. Turn it off in Settings → General.
- **Resizing stays put.** A window on an edge stays on it, and any other window grows around its middle. From Full, it shrinks back to the side it came from.
- **Center** moves the window to the middle. A maximized window comes down to ⅔ width and height first.
- **The menu bar shows the truth.** The icon draws the focused window's real layout and updates live as you drag.
- **Stubborn windows are handled.** Apps with a fixed or minimum size (System Settings, terminals on a character grid) stay on their edge, and the toggle turns around there.

## Default shortcuts

| Action               | Shortcut |
| -------------------- | -------- |
| Snap Left            | ⌃⌥←      |
| Snap Right           | ⌃⌥→      |
| Snap Top             | ⌃⌥↑      |
| Snap Bottom          | ⌃⌥↓      |
| Maximize             | ⌃⌥↩      |
| Center               | ⌃⌥C      |
| Toggle Width         | ⌃⌥Space  |
| Toggle Height        | ⌃⌥⇧Space |
| Move to Next Display | ⌃⌥⌘→     |

## Download

[Download Snaplet.zip](https://github.com/rickycourtes/Snaplet/releases/latest/download/Snaplet.zip) (macOS 13 or later), unzip it and move `Snaplet.app` to `/Applications`.

Snaplet isn't notarized, so the first time you open it macOS blocks it. Open **System Settings → Privacy & Security** and click **Open Anyway**.

Snaplet checks GitHub for a newer release once a day and shows **Update Available** in its menu when there is one (turn this off in Settings → General). Choose it to download the new version: Snaplet checks the download against GitHub's checksum, replaces itself and relaunches. It never installs anything without asking.

## Requirements

- macOS 13 Ventura or later
- Swift 5.9+ (Xcode 15 or the Command Line Tools)

## Build from source

```bash
./build.sh
```

This builds a release binary and puts an ad-hoc signed `Snaplet.app` next to the script. Move it to `/Applications` and open it.

## Permissions

Snaplet moves windows through the Accessibility API, so on first launch macOS asks you to allow it in **System Settings → Privacy & Security → Accessibility**. Global shortcuts don't need any extra permission.

After a rebuild the ad-hoc signature changes, so you may need to remove and re-add Snaplet in the Accessibility list.

## License

MIT. See [LICENSE](LICENSE).
