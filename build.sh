#!/bin/zsh
# Builds Snaplet.app next to this script.
set -euo pipefail
cd "$(dirname "$0")"

# Always for Apple silicon, whichever kind of Mac builds it (releases may be built on an Intel one).
swift build -c release --arch arm64
BIN=$(swift build -c release --arch arm64 --show-bin-path)
APP="Snaplet.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Snaplet" "$APP/Contents/MacOS/Snaplet"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Snaplet</string>
    <key>CFBundleDisplayName</key><string>Snaplet</string>
    <key>CFBundleIdentifier</key><string>com.rickycourtes.snaplet</string>
    <key>CFBundleExecutable</key><string>Snaplet</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>4.9</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Sign with a stable identity when available so macOS keeps Accessibility access across rebuilds;
# an ad-hoc signature changes every build and makes you re-grant it.
# To create one: a self-signed "Code Signing" certificate named "Snaplet Local Signing" in the login keychain.
# Prefer the Developer ID certificate (the one releases are signed with) so a local build and a downloaded
# update share one designated requirement; mixing identities makes macOS ask for Accessibility again.
IDENTITY="${SNAPLET_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
    IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)
fi
IDENTITY="${IDENTITY:-Snaplet Local Signing}"
if security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
    if [[ "$IDENTITY" == "Developer ID Application:"* ]]; then
        # Release signing: notarization requires the hardened runtime and a secure timestamp.
        codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
    else
        codesign --force --sign "$IDENTITY" "$APP"
    fi
else
    echo "Signing identity \"$IDENTITY\" not found; using ad-hoc signature (Accessibility must be re-granted after each build)."
    codesign --force --sign - "$APP"
fi
echo "Built $(pwd)/$APP"
