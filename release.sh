#!/bin/zsh
# Builds, signs (Developer ID), notarizes and staples Snaplet, and writes Snaplet.zip next to this script.
#
# Signing identity: $SNAPLET_SIGN_IDENTITY, or the first "Developer ID Application" certificate in the keychain.
# Notarization credentials, either:
#   - NOTARY_PROFILE=<name>  a profile saved once with: xcrun notarytool store-credentials <name>
#   - APPLE_API_KEY_PATH, APPLE_API_KEY_ID, APPLE_API_ISSUER_ID  an App Store Connect API key (used by CI)
set -euo pipefail
cd "$(dirname "$0")"

IDENTITY="${SNAPLET_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
    IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)
fi
if [[ -z "$IDENTITY" ]]; then
    echo "No \"Developer ID Application\" certificate found. Set SNAPLET_SIGN_IDENTITY." >&2
    exit 1
fi

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    auth=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${APPLE_API_KEY_PATH:-}" && -n "${APPLE_API_KEY_ID:-}" && -n "${APPLE_API_ISSUER_ID:-}" ]]; then
    auth=(--key "$APPLE_API_KEY_PATH" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID")
else
    echo "No notarization credentials. Set NOTARY_PROFILE, or APPLE_API_KEY_PATH, APPLE_API_KEY_ID and APPLE_API_ISSUER_ID." >&2
    exit 1
fi

APP="Snaplet.app"
VERSION=$(sed -n 's|.*CFBundleShortVersionString</key><string>\(.*\)</string>.*|\1|p' build.sh)

# The updater compares the release tag with the app's version, so a tagged build must match.
TAG="${GITHUB_REF_NAME:-}"
if [[ "$TAG" == v* && "${TAG#v}" != "$VERSION" ]]; then
    echo "Tag $TAG doesn't match the version in build.sh ($VERSION)." >&2
    exit 1
fi

export SNAPLET_SIGN_IDENTITY="$IDENTITY"
./build.sh
codesign --verify --deep --strict --verbose=2 "$APP"

SUBMIT_ZIP="Snaplet-notarize.zip"
rm -f "$SUBMIT_ZIP" Snaplet.zip
ditto -c -k --keepParent "$APP" "$SUBMIT_ZIP"

echo "Submitting to Apple's notary service (usually a few minutes)..."
LOG=$(xcrun notarytool submit "$SUBMIT_ZIP" "${auth[@]}" --wait 2>&1) || { echo "$LOG" >&2; exit 1; }
echo "$LOG"
rm -f "$SUBMIT_ZIP"
if ! grep -q "status: Accepted" <<<"$LOG"; then
    ID=$(sed -n 's/^ *id: *//p' <<<"$LOG" | head -1)
    echo "Notarization was not accepted. Details: xcrun notarytool log $ID <credentials>" >&2
    exit 1
fi

xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"

ditto -c -k --keepParent "$APP" Snaplet.zip
echo "Ready to release: $(pwd)/Snaplet.zip (version $VERSION)"
