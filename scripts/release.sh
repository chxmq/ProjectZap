#!/usr/bin/env bash
# Cut a release: build + package build/Zap.dmg (package-dmg.sh signs it, and notarizes it when
# ZAP_NOTARY_PROFILE is set), then sign it for Sparkle and write site/appcast.xml.
# Upload site/ as a whole: the appcast points at downloads/Zap.dmg next to it.
# Usage: ./scripts/release.sh
# Env: ZAP_APPCAST_URL + ZAP_SPARKLE_PUBLIC_KEY (required); ZAP_NOTARY_PROFILE, ZAP_SIGNING_IDENTITY (optional).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SPARKLE_BIN="${ROOT}/.build/artifacts/sparkle/Sparkle/bin"   # Sparkle's tools, fetched by SwiftPM
APPCAST="${ROOT}/site/appcast.xml"

if [[ -z "${ZAP_APPCAST_URL:-}" || -z "${ZAP_SPARKLE_PUBLIC_KEY:-}" ]]; then
  cat >&2 <<EOF
ERROR: set ZAP_APPCAST_URL and ZAP_SPARKLE_PUBLIC_KEY first. One-time setup:
  1. swift package resolve
  2. .build/artifacts/sparkle/Sparkle/bin/generate_keys
     Creates the EdDSA update-signing key in your login Keychain and prints its public key.
     Back up the private key (generate_keys -x <file>, keep it offline): lose it and installed
     copies can never be updated again.
  3. export ZAP_SPARKLE_PUBLIC_KEY="<the public key it printed>"
     export ZAP_APPCAST_URL="https://<your site>/appcast.xml"
  4. Serve the site/ folder over HTTPS at that address, so appcast.xml and downloads/Zap.dmg are reachable.
EOF
  exit 1
fi

"${ROOT}/scripts/package-dmg.sh"

# An appcast signed with another key than the app's SUPublicEDKey is refused by every installed copy.
if [[ "$("${SPARKLE_BIN}/generate_keys" -p 2>/dev/null)" != "$ZAP_SPARKLE_PUBLIC_KEY" ]]; then
  echo "ERROR: ZAP_SPARKLE_PUBLIC_KEY is not the public half of the EdDSA key in your Keychain (see generate_keys -p)." >&2
  exit 1
fi

# generate_appcast signs every archive in a folder: give it only this DMG, under the name the site serves.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp "${ROOT}/build/Zap.dmg" "$STAGE/Zap.dmg"
# One item, the latest: older items would point at the same, now replaced, downloads/Zap.dmg.
rm -f "$APPCAST"
echo "==> Writing site/appcast.xml"
"${SPARKLE_BIN}/generate_appcast" --download-url-prefix "${ZAP_APPCAST_URL%/*}/downloads/" -o "$APPCAST" "$STAGE"

echo "==> Done: upload site/ so ${ZAP_APPCAST_URL} and ${ZAP_APPCAST_URL%/*}/downloads/Zap.dmg are served"
