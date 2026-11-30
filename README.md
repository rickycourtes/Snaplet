# <sup><img src="assets/icon.svg" width="48" height="48" alt="" align="texttop"></sup>&nbsp; Snaplet

A tiny macOS menu bar app for snapping windows with keyboard shortcuts. Halves, thirds, quarters and more, across multiple displays.

<img src="assets/screenshot.webp" alt="Screenshot of Snaplet" width="720">

## Features

- **Snap left, right, top or bottom** at the current snap size
- **Toggle the snap size** (½, ⅔, ⅓, ¾, ¼, 60%, 40%, Full). Pick which sizes the toggle cycles through
- **Maximize**, **center**, and **move to the next display**
- **Repeat press**: press a snap again to move the window to the display in that direction, cycle to the next size, or do nothing
- **Custom shortcuts**: record any key combination in Settings
- **Window gaps**: optional spacing between windows and screen edges (0–40 pt)
- **On-screen indicator**: a small HUD confirms each action
- **Menu bar icon** shows the current snap size at a glance
- Launch at login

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
