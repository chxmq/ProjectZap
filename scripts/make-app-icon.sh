#!/usr/bin/env bash
# Build Zap.icns for macOS from a 1024×1024 master PNG (default: Android launcher).
# Prefer: run scripts/sync-zap-app-icon.sh from repo root (renders SVG → PNG + this script).
# Requires: sips, iconutil (macOS).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$ROOT/.." && pwd)"
SRC="${1:-${REPO}/android/app/src/main/res/drawable/ic_launcher.png}"
ICONSET="${ROOT}/Sources/Zap/Resources/Zap.iconset"
ICNS_OUT="${ROOT}/Sources/Zap/Resources/Zap.icns"

if [[ ! -f "$SRC" ]]; then
  echo "make-app-icon: missing master icon: $SRC" >&2
  exit 1
fi

if ! command -v sips &>/dev/null || ! command -v iconutil &>/dev/null; then
  echo "make-app-icon: need sips and iconutil (macOS only)" >&2
  exit 1
fi

TMP_MASTER="$(mktemp -t zapicon).png"
trap 'rm -f "$TMP_MASTER"' EXIT

# Source file is JPEG data with .png extension; normalize to real PNG for iconutil.
sips -s format png "$SRC" --out "$TMP_MASTER" >/dev/null

rm -rf "$ICONSET"
mkdir -p "$ICONSET"

# macOS iconset naming → pixel dimensions (see iconutil(1))
declare -a JOBS=(
  "16:icon_16x16.png"
  "32:icon_16x16@2x.png"
  "32:icon_32x32.png"
  "64:icon_32x32@2x.png"
  "128:icon_128x128.png"
  "256:icon_128x128@2x.png"
  "256:icon_256x256.png"
  "512:icon_256x256@2x.png"
  "512:icon_512x512.png"
  "1024:icon_512x512@2x.png"
)

for spec in "${JOBS[@]}"; do
  IFS=: read -r size name <<< "$spec"
  sips -z "$size" "$size" "$TMP_MASTER" --out "$ICONSET/$name" >/dev/null
done

rm -f "$ICNS_OUT"
iconutil -c icns "$ICONSET" -o "$ICNS_OUT"
rm -rf "$ICONSET"
echo "make-app-icon: wrote $ICNS_OUT"
