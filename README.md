# <sup><img src="assets/icon.svg" width="48" height="48" alt="" align="texttop"></sup>&nbsp; Snaplet

A tiny macOS menu bar app for snapping windows with keyboard shortcuts. Halves, thirds, quarters and more, across multiple displays.

<img src="assets/screenshot.webp" alt="Four windows snapped into the quarters of a screen, with 20 pt gaps between them and around the edges" width="720">

*Four windows in the quarters of the screen with a 20 pt gap. Snap each one to a side, then toggle its width and height to ½.*

## Features

- **Snap left, right, top or bottom**, keeping the window's size
- **Toggle width or height** (½, ⅔, ⅓, ¾, ¼, 60%, 40%, Full). Pick which sizes the toggles cycle through, or pick one from the menu
- **Maximize**, **center**, and **move to the next display**
- **Auto Arrange** lays out every window on the display at once, sized around what each app allows, with the focused window in the lead spot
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
- **Middle stops for small windows.** A window that leaves at least 20% of the screen free on each side when centered stops in the center on its way across: ⌃⌥→ from the left goes to the center, then the right (the same for up and down with height). Bigger windows go straight to the other edge. Turn it off in Settings → General.
- **Resizing stays put.** A window on an edge stays on it, and any other window grows around its middle. From Full, it shrinks back to the side it came from.
- **Center** moves the window to the middle. A maximized window comes down to ⅔ width and height first.
- **The menu bar shows the truth.** The icon draws the focused window's real layout and updates live as you drag.
- **Stubborn windows are handled.** Apps with a fixed or minimum size (System Settings, terminals on a character grid) stay on their edge, and the toggle turns around there.
- **Locked aspect ratios are kept.** A window that only scales as a whole (many audio apps and video players) is maximized to the full height with its width following, or to the full width if that would run off the screen. Window gaps still apply, and either toggle scales the whole window. Snaplet notices these windows the first time it resizes them.

## Commands

Every command is in the menu bar menu and has a global shortcut you can change.

| Command              | Default  | What it does |
| -------------------- | -------- | ------------ |
| Snap Left            | ⌃⌥←      | Move the window to the left edge, keeping its size |
| Snap Right           | ⌃⌥→      | Move the window to the right edge, keeping its size |
| Snap Top             | ⌃⌥↑      | Move the window to the top edge, keeping its size |
| Snap Bottom          | ⌃⌥↓      | Move the window to the bottom edge, keeping its size |
| Maximize             | ⌃⌥↩      | Fill the screen |
| Center               | ⌃⌥C      | Move the window to the middle (a maximized window comes down to ⅔ first) |
| Toggle Width         | ⌃⌥Space  | Step the width through your chosen sizes, up to Full and back down |
| Toggle Height        | ⌃⌥⇧Space | Step the height the same way |
| Move to Next Display | ⌃⌥⌘→     | Send the window to the next display, wrapping around |
| Auto Arrange         | ⌃⌥A      | Resize and place all windows on the active display in one layout, the focused window first |

The **Width** and **Height** submenus set a size directly: ½, ⅔, ⅓, ¾, ¼, 60%, 40% or Full.

## Settings

Open **Settings…** from the menu (⌘,).

- **Shortcuts**: record any key combination for each command, or restore the defaults
- **Toggle sizes**: choose which sizes the width and height toggles cycle through
- **Arrows**: stop in the middle on the way across for windows that leave a 20% strip on each side when centered
- **Repeat press**: move to the display in that direction, or do nothing
- **Appearance**: window gap (0–40 pt), on-screen indicator, animation
- **System**: launch at login, Accessibility permission status
- **Updates**: automatic daily check, **Check Now** and **Install**

## Download

[Download Snaplet.dmg](https://github.com/rickycourtes/Snaplet/releases/latest/download/Snaplet.dmg) (macOS 13 or later), open it and drag `Snaplet.app` onto Applications.

Snaplet is signed and notarized by Apple, so it opens like any other app: no warnings and nothing to approve in Privacy & Security.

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

## Releasing

Maintainers: raise the version in `build.sh`, commit, then push a matching tag (`git tag v4.1 && git push origin v4.1`). The Release workflow builds, signs with the Developer ID certificate, notarizes, staples and publishes `Snaplet.dmg` (and `Snaplet.zip`, which the in-app updater downloads). To do the same locally, run `./release.sh` with `NOTARY_PROFILE` set to a profile saved by `xcrun notarytool store-credentials`.

The workflow needs these repository secrets: `MACOS_CERT_P12_BASE64`, `MACOS_CERT_PASSWORD`, `APPLE_API_KEY_P8_BASE64`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID`.

## License

MIT. See [LICENSE](LICENSE).
