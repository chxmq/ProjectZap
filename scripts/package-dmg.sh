#!/usr/bin/env bash
# Build a release Zap.app and package it as build/Zap.dmg (drag-to-Applications),
# then copy it to site/downloads/ so the website's Download button serves it.
# Usage: ./scripts/package-dmg.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

"${ROOT}/scripts/build-app.sh" release

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "${ROOT}/build/Zap.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "${ROOT}/build/Zap.dmg"
hdiutil create -volname "Zap" -srcfolder "$STAGE" -ov -format UDZO "${ROOT}/build/Zap.dmg" >/dev/null

mkdir -p "${ROOT}/site/downloads"
cp "${ROOT}/build/Zap.dmg" "${ROOT}/site/downloads/Zap.dmg"
echo "==> Done: build/Zap.dmg (also copied to site/downloads/)"
