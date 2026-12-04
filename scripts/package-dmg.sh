#!/usr/bin/env bash
# Build a release Zap.app and package it as build/Zap.dmg (drag-to-Applications),
# sign the DMG, notarize + staple it when ZAP_NOTARY_PROFILE is set, then copy it
# to site/downloads/ so the website's Download button serves it.
# Usage: ./scripts/package-dmg.sh
# Env: ZAP_NOTARY_PROFILE = a `xcrun notarytool store-credentials` profile name.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${ROOT}/build/Zap.app"
DMG="${ROOT}/build/Zap.dmg"

"${ROOT}/scripts/build-app.sh" release

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "Zap" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

# Same identity build-app.sh used: the pinned one, else the app's own signing certificate.
SIGN_NAME="$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -n 1)"
SIGN_IDENTITY="${ZAP_SIGNING_IDENTITY:-$SIGN_NAME}"
if [[ -z "$SIGN_NAME" ]]; then
  echo "==> App is ad-hoc signed; leaving the DMG unsigned"
else
  echo "==> Signing DMG with: $SIGN_NAME"
  case "$SIGN_NAME" in
    "Developer ID Application"*|"Apple Development"*|"Mac Developer"*) TS=--timestamp ;;
    *) TS=--timestamp=none ;;  # Apple's timestamp service won't serve self-signed certs.
  esac
  codesign --force --sign "$SIGN_IDENTITY" "$TS" "$DMG"
fi

if [[ -n "${ZAP_NOTARY_PROFILE:-}" ]]; then
  if [[ "$SIGN_NAME" != "Developer ID Application"* ]]; then
    echo "ERROR: notarization needs a Developer ID Application identity; the app is signed by '${SIGN_NAME:-ad-hoc}'." >&2
    exit 1
  fi
  echo "==> Notarizing (profile: $ZAP_NOTARY_PROFILE); this can take a few minutes"
  xcrun notarytool submit "$DMG" --keychain-profile "$ZAP_NOTARY_PROFILE" --wait
  echo "==> Stapling the notarization ticket"
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
else
  echo "==> Notarization skipped: ZAP_NOTARY_PROFILE is not set. Once you have a Developer ID, run 'xcrun notarytool store-credentials' to create a profile, then set ZAP_NOTARY_PROFILE."
fi

mkdir -p "${ROOT}/site/downloads"
cp "$DMG" "${ROOT}/site/downloads/Zap.dmg"
echo "==> Done: build/Zap.dmg (also copied to site/downloads/)"
