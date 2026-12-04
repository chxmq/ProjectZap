#!/usr/bin/env bash
set -euo pipefail

# Builds Zap.app from the SwiftPM executable.
#
# Why an .app bundle? macOS TCC (Privacy) only reliably grants/persists
# Screen Recording, Accessibility, Microphone, and Speech Recognition
# permissions to *bundled, signed* apps. A raw `swift run` binary will
# always be treated as a "new" app and lose its grants on every rebuild.
#
# Usage: ./scripts/build-app.sh [debug|release]

CONFIG="${1:-debug}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"        # → repo root
APP_DIR="${ROOT}/build/Zap.app"
BIN_NAME="Zap"
BUNDLE_ID="com.zap.app"
ENTITLEMENTS="${ROOT}/Sources/Zap/Resources/Zap.entitlements"

if [[ ! -f "${ROOT}/Sources/Zap/Resources/Zap.icns" ]]; then
  echo "==> App icon"
  PNG="$(mktemp -t zapicon).png"
  python3 "${ROOT}/scripts/rasterize-icon.py" "${ROOT}/assets/brand/zap-app-icon.svg" "$PNG" \
    && bash "${ROOT}/scripts/make-app-icon.sh" "$PNG" || echo "WARNING: icon not generated"
  rm -f "$PNG"
fi

echo "==> Building SwiftPM executable ($CONFIG) from $ROOT"
cd "$ROOT"
if [[ "$CONFIG" == "release" ]]; then
  swift build -c release
  BIN_SRC="${ROOT}/.build/release/${BIN_NAME}"
else
  swift build
  BIN_SRC="${ROOT}/.build/debug/${BIN_NAME}"
fi

if [[ ! -f "$BIN_SRC" ]]; then
  ARCH_DIR=$(ls -d "${ROOT}"/.build/*-apple-macosx/${CONFIG} 2>/dev/null | head -n 1 || true)
  if [[ -n "$ARCH_DIR" && -f "${ARCH_DIR}/${BIN_NAME}" ]]; then
    BIN_SRC="${ARCH_DIR}/${BIN_NAME}"
  fi
fi

if [[ ! -f "$BIN_SRC" ]]; then
  echo "ERROR: Couldn't locate compiled Zap executable." >&2
  exit 1
fi

echo "==> Assembling Zap.app at $APP_DIR"
mkdir -p "$(dirname "$APP_DIR")"
rm -rf "$APP_DIR"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"

ICNS_SRC="${ROOT}/Sources/Zap/Resources/Zap.icns"
if [[ -f "$ICNS_SRC" ]]; then
  cp "$ICNS_SRC" "${APP_DIR}/Contents/Resources/Zap.icns"
else
  echo "WARNING: Zap.icns missing after make-app-icon; Dock icon will be generic." >&2
fi

cp "$BIN_SRC" "${APP_DIR}/Contents/MacOS/${BIN_NAME}"
chmod +x "${APP_DIR}/Contents/MacOS/${BIN_NAME}"

cat > "${APP_DIR}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Zap</string>
  <key>CFBundleDisplayName</key><string>Zap</string>
  <key>CFBundleExecutable</key><string>${BIN_NAME}</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <!-- false = show Dock icon + Cmd-Tab; true = menu-bar-only agent (looks like "won't open") -->
  <key>LSUIElement</key><false/>
  <key>CFBundleIconFile</key><string>Zap</string>
  <key>NSScreenCaptureUsageDescription</key><string>Zap reads your screen to answer questions about it and to point at the controls a task needs.</string>
  <key>NSMicrophoneUsageDescription</key><string>Zap uses the microphone when you speak a question or a task.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Zap uses Speech Recognition to turn what you say into text.</string>
  <key>NSAppleEventsUsageDescription</key><string>Zap uses automation to open apps and read the page you are on while it guides you through a task.</string>
  <key>NSHumanReadableCopyright</key><string>Copyright © 2026</string>
</dict>
</plist>
PLIST

# Pick the most stable code signing identity we can find. Order:
#   1. Explicit override from ZAP_SIGNING_IDENTITY
#   2. Apple Developer ID Application (best — for distribution)
#   3. Apple Development (perfect for local dev — Apple-trusted, TCC remembers grants)
#   4. Self-signed "Zap Local Signer" (fallback from setup-signing.sh)
#   5. Ad-hoc (worst — TCC will reset every rebuild)
SIGN_IDENTITY="${ZAP_SIGNING_IDENTITY:-}"
SIGN_NAME="$SIGN_IDENTITY"
if [[ -z "$SIGN_IDENTITY" ]]; then
  IDS="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  for needle in "Developer ID Application" "Apple Development" "Mac Developer" "Zap Local Signer"; do
    matches="$(echo "$IDS" | grep -c "\"$needle" || true)"
    if [[ "$matches" -gt 1 ]]; then
      echo "==> WARNING: Found $matches '$needle' identities. Pinning is recommended:" >&2
      echo "    Set ZAP_SIGNING_IDENTITY=\"<SHA-1 hash or full identity name>\" before building." >&2
      echo "$IDS" | grep "\"$needle" | sed 's/^/      /' >&2
    fi
    if [[ "$matches" -ge 1 ]]; then
      line="$(echo "$IDS" | grep "\"$needle" | head -n 1)"
      SIGN_NAME="$(echo "$line" | sed -E 's/.*"([^"]+)".*/\1/')"
      # Sign by SHA-1 hash: two certs with the same name (e.g. a renewed one) make codesign fail "ambiguous".
      SIGN_IDENTITY="$(echo "$line" | awk '{print $2}')"
      break
    fi
  done
fi
echo "==> Code signing identity: ${SIGN_NAME:-(ad-hoc fallback)}"

# Strip extended attributes that can perturb the signature
xattr -cr "$APP_DIR" 2>/dev/null || true

# `--timestamp=none` makes the signature deterministic; otherwise codesign
# embeds the wall-clock time and the cdhash drifts between rebuilds, which
# resets some TCC permissions (notably Screen Recording).
SIGN_FLAGS=(--force --deep --identifier "$BUNDLE_ID" --timestamp=none)
if [[ -f "$ENTITLEMENTS" ]]; then
  SIGN_FLAGS+=(--entitlements "$ENTITLEMENTS")
fi

if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "==> Signing with stable identity: $SIGN_IDENTITY"
  codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_IDENTITY" "$APP_DIR"
else
  echo "==> Ad-hoc signing (TCC and Keychain grants WILL reset on each rebuild)"
  echo "    Run scripts/setup-signing.sh once for a stable identity."
  codesign "${SIGN_FLAGS[@]}" --sign - "$APP_DIR"
fi

xattr -dr com.apple.quarantine "$APP_DIR" 2>/dev/null || true

echo "==> Done: $APP_DIR"
echo "Run with: open \"$APP_DIR\""
