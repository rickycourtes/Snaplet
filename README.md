# <sup><img src="assets/icon.svg" width="48" height="48" alt="" align="texttop"></sup>&nbsp; Snaplet

A tiny macOS menu bar app for snapping windows with keyboard shortcuts. Halves, thirds, quarters and more, across multiple displays.

<img src="assets/screenshot.webp" alt="Screenshot of Snaplet" width="720">

## Features

- **Snap left, right, top or bottom**, keeping the window's size
- **Toggle the snap size** (½, ⅔, ⅓, ¾, ¼, 60%, 40%, Full). Pick which sizes the toggle cycles through
- **Maximize**, **center**, and **move to the next display**
- **Repeat press**: press a snap again to move the window to the display in that direction, or do nothing
- **Custom shortcuts**: record any key combination in Settings
- **Window gaps**: optional spacing between windows and screen edges (0–40 pt)
- **On-screen indicator**: a small HUD confirms each action
- **Menu bar icon** shows the current snap size at a glance
- Launch at login

## What's different

Most window managers snap every window to a fixed layout. Snaplet keeps what you already set up and only changes what you ask for.

- **Snapping keeps the window's size.** A window you resized by hand keeps its custom width. At Full, an arrow snaps to half instead (the menu shows ½ so you know), since a full-screen snap wouldn't move anything. Only the **Toggle Snap Size** shortcut changes the size.
- **The toggle goes back and forth.** It steps up to Full and then back down again (⅓ → ½ → ⅔ → Full → ⅔ → ½ → ⅓ → …), starting from wherever the window is now. A window centered with ⌃⌥C grows and shrinks from its center, keeping its shape. Middle and center windows scale both ways at once. A window's own size is kept as an extra Custom stop in its loop. Hold the shortcut to keep stepping, and windows with a minimum size turn around at it instead of getting stuck, including at the bottom and right edges.
- **Height and position are left alone.** Snapping left or right only changes the width and pins the window to that edge; its height and vertical position stay. Top and bottom snaps do the same for width.
- **A middle stop on both axes.** ⌃⌥↑ from the bottom stops in the vertical middle before the top (⌃⌥↓ the same on the way down), and ⌃⌥→ from the left stops in a center column before the right (⌃⌥← the same back). The size toggle keeps a middle window in the middle.
- **Near enough counts.** A window within 3% of a preset snaps to that preset exactly, so slightly nudged windows line back up.
- **The menu bar shows the truth.** The icon draws the focused window's real layout, updates live as you drag, and says **Custom** when a window isn't at any preset instead of pretending it's the nearest one.
- **Stubborn windows are handled.** Apps with a fixed or minimum size (System Settings, terminals on a character grid) stay on the edge you snapped them to, and the HUD tells you the app kept its own size.

## Default shortcuts

| Action               | Shortcut |
| -------------------- | -------- |
| Snap Left            | ⌃⌥←      |
| Snap Right           | ⌃⌥→      |
| Snap Top             | ⌃⌥↑      |
| Snap Bottom          | ⌃⌥↓      |
| Maximize             | ⌃⌥↩      |
| Center               | ⌃⌥C      |
| Toggle Snap Size     | ⌃⌥Space  |
| Move to Next Display | ⌃⌥⌘→     |

## Download

[Download Snaplet.zip](https://github.com/rickycourtes/Snaplet/releases/latest/download/Snaplet.zip) (macOS 13 or later), unzip it and move `Snaplet.app` to `/Applications`.

Snaplet isn't notarized, so the first time you open it macOS blocks it. Open **System Settings → Privacy & Security** and click **Open Anyway**.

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
