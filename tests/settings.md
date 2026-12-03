# Settings

## default sizes

The default enabled sizes are 1/2, 2/3, 1/3 and 1.0, in that order.

## at least one size

Disabling sizes through `setSize(_:enabled:)` can never leave `enabledSizes` empty.

## current size stays valid

When `enabledSizes` changes so it no longer contains `currentSize`, `currentSize` becomes the first enabled size.

## default shortcuts match the README

Every shortcut in the README's "Default shortcuts" table matches `Hotkey.defaults` (key and modifiers), and every command in `Hotkey.defaults` appears in that table.

## gap range

The Settings UI limits the gap to 0–40 pt, as the README says.
