# Settings

## default sizes

The default enabled sizes are 1/2, 2/3, 1/3 and 1.0, in that order.

## at least one size

Disabling sizes through `setSize(_:enabled:)` can never leave `enabledSizes` empty.

## default shortcuts match the README

Every shortcut in the README's "Default shortcuts" table matches `Hotkey.defaults` (key and modifiers), and every command in `Hotkey.defaults` appears in that table.

## gap range

The Settings UI limits the gap to 0–40 pt, as the README says.

## animation is on by default

`Settings.animate` (saved as `animateResize`) is true until turned off; a saved `false` is kept.
