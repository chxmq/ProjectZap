#!/usr/bin/env bash
set -euo pipefail

# Builds Zap.app from the SwiftPM executable.
#
# Why an .app bundle? macOS TCC (Privacy) only reliably grants/persists
# Screen Recording, Accessibility, Microphone, and Speech Recognition
# permissions to *bundled, signed* apps. A raw `swift run` binary will
# always be treated as a "new" app and lose its grants on every rebuild.
#
# Usage: ./scripts/build-app.sh [release|debug]   (release by default)
# Env: ZAP_VERSION overrides the VERSION file; ZAP_SIGNING_IDENTITY pins the signing identity;
#      ZAP_APPCAST_URL + ZAP_SPARKLE_PUBLIC_KEY turn on Sparkle auto-update (see scripts/release.sh).

CONFIG="${1:-release}"
case "$CONFIG" in
  release|debug) ;;
  *) echo "Usage: $0 [release|debug]" >&2; exit 1 ;;
esac
ROOT="$(cd "$(dirname "$0")/.." && pwd)"        # → repo root
APP_DIR="${ROOT}/build/Zap.app"
BIN_NAME="Zap"
BUNDLE_ID="com.zap.app"
ENTITLEMENTS="${ROOT}/Sources/Zap/Resources/Zap.entitlements"
VERSION="${ZAP_VERSION:-$(tr -d '[:space:]' < "${ROOT}/VERSION")}"
if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
  echo "ERROR: version '$VERSION' must be up to three dot-separated numbers, e.g. 1.2.3." >&2
  exit 1
fi
BUILD_NUMBER="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"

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

echo "==> Assembling Zap.app $VERSION ($BUILD_NUMBER) at $APP_DIR"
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

# Sparkle (auto-update) is a dynamic framework SwiftPM leaves next to the binary; ditto keeps its symlinks.
mkdir -p "${APP_DIR}/Contents/Frameworks"
ditto "$(dirname "$BIN_SRC")/Sparkle.framework" "${APP_DIR}/Contents/Frameworks/Sparkle.framework"

for f in "${ROOT}"/THIRD_PARTY_NOTICES*; do
  if [[ -f "$f" ]]; then cp "$f" "${APP_DIR}/Contents/Resources/"; fi
done

cat > "${APP_DIR}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Zap</string>
  <key>CFBundleDisplayName</key><string>Zap</string>
  <key>CFBundleExecutable</key><string>${BIN_NAME}</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <!-- false = show Dock icon + Cmd-Tab; true = menu-bar-only agent (looks like "won't open") -->
  <key>LSUIElement</key><false/>
  <key>CFBundleIconFile</key><string>Zap</string>
  <key>NSScreenCaptureUsageDescription</key><string>Zap reads your screen to answer questions about it and to point at the controls a task needs.</string>
  <key>NSMicrophoneUsageDescription</key><string>Zap uses the microphone when you speak a question or a task.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Zap uses Speech Recognition to turn what you say into text.</string>
  <key>NSHumanReadableCopyright</key><string>Copyright © 2026 Yash Saraogi. All rights reserved.</string>
</dict>
</plist>
PLIST

# Sparkle's feed and EdDSA public key; without both the app's updater stays off.
if [[ -n "${ZAP_APPCAST_URL:-}" && -n "${ZAP_SPARKLE_PUBLIC_KEY:-}" ]]; then
  if [[ "$ZAP_APPCAST_URL" != https://* ]]; then
    echo "ERROR: ZAP_APPCAST_URL must be an https:// URL." >&2
    exit 1
  fi
  echo "==> Auto-update feed: $ZAP_APPCAST_URL"
  plutil -insert SUFeedURL -string "$ZAP_APPCAST_URL" "${APP_DIR}/Contents/Info.plist"
  plutil -insert SUPublicEDKey -string "$ZAP_SPARKLE_PUBLIC_KEY" "${APP_DIR}/Contents/Info.plist"
else
  echo "==> Auto-update off: set ZAP_APPCAST_URL and ZAP_SPARKLE_PUBLIC_KEY to turn it on (see scripts/release.sh)"
fi

# Pick the most stable code signing identity we can find. Order:
#   1. Explicit override from ZAP_SIGNING_IDENTITY
#   2. Apple Developer ID Application (best — for distribution)
#   3. Apple Development (perfect for local dev — Apple-trusted, TCC remembers grants)
#   4. Self-signed "Zap Local Signer" (fallback from setup-signing.sh)
#   5. Ad-hoc (worst — TCC will reset every rebuild)
SIGN_IDENTITY="${ZAP_SIGNING_IDENTITY:-}"
SIGN_NAME="$SIGN_IDENTITY"
IDS="$(security find-identity -v -p codesigning 2>/dev/null || true)"
if [[ -n "$SIGN_IDENTITY" ]]; then
  # Pinned by hash or name: look up the full name, which decides the timestamp below.
  line="$(echo "$IDS" | grep -F -e " $SIGN_IDENTITY " -e "\"$SIGN_IDENTITY" | head -n 1 || true)"
  if [[ -n "$line" ]]; then SIGN_NAME="$(echo "$line" | sed -E 's/.*"([^"]+)".*/\1/')"; fi
else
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

# Hardened runtime (required for notarization). No --deep: nested code is signed on its own,
# inside-out (Sparkle's helpers, then Sparkle.framework), before the app.
SIGN_FLAGS=(--force --options runtime --sign "${SIGN_IDENTITY:--}")
case "$SIGN_NAME" in
  # Apple-issued identities get a secure timestamp, which notarization requires.
  "Developer ID Application"*|"Apple Development"*|"Mac Developer"*) SIGN_FLAGS+=(--timestamp) ;;
  # Self-signed or ad-hoc: Apple's timestamp service won't serve these certs, and a
  # timestamp-free signature stays identical across rebuilds, so Screen Recording keeps its grant.
  *) SIGN_FLAGS+=(--timestamp=none) ;;
esac

if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "==> Signing with stable identity: $SIGN_IDENTITY"
else
  echo "==> Ad-hoc signing (TCC and Keychain grants WILL reset on each rebuild)"
  echo "    Run scripts/setup-signing.sh once for a stable identity."
fi

# Sparkle's documented order; Downloader.xpc keeps its own (sandbox) entitlements.
SPARKLE="${APP_DIR}/Contents/Frameworks/Sparkle.framework"
codesign "${SIGN_FLAGS[@]}" "${SPARKLE}/Versions/B/XPCServices/Installer.xpc"
codesign "${SIGN_FLAGS[@]}" --preserve-metadata=entitlements "${SPARKLE}/Versions/B/XPCServices/Downloader.xpc"
codesign "${SIGN_FLAGS[@]}" "${SPARKLE}/Versions/B/Autoupdate"
codesign "${SIGN_FLAGS[@]}" "${SPARKLE}/Versions/B/Updater.app"
codesign "${SIGN_FLAGS[@]}" "$SPARKLE"

APP_ENTITLEMENTS="$ENTITLEMENTS"
if [[ "$(codesign -dv "$SPARKLE" 2>&1)" == *"TeamIdentifier=not set"* ]]; then
  # Library validation only loads frameworks signed with the app's Team ID; a self-signed or ad-hoc
  # identity has none, so Zap could not load Sparkle.framework. Goes away with a Developer ID.
  echo "==> No Team ID on this identity: adding disable-library-validation so Zap can load Sparkle.framework"
  APP_ENTITLEMENTS="$(mktemp -t zap-entitlements)"
  trap 'rm -f "$APP_ENTITLEMENTS"' EXIT
  cp "$ENTITLEMENTS" "$APP_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" "$APP_ENTITLEMENTS"
fi
codesign "${SIGN_FLAGS[@]}" --identifier "$BUNDLE_ID" --entitlements "$APP_ENTITLEMENTS" "$APP_DIR"

xattr -dr com.apple.quarantine "$APP_DIR" 2>/dev/null || true

echo "==> Done: $APP_DIR"
echo "Run with: open \"$APP_DIR\""
