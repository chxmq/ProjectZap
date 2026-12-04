#!/usr/bin/env bash
set -euo pipefail

# Creates a stable, self-signed code signing identity in the user's
# login keychain so that Zap.app keeps its macOS Privacy (TCC) grants
# and Keychain ACLs across rebuilds.
#
# Why: ad-hoc signing (`codesign -s -`) produces a brand new identity
# every time the binary changes, which makes macOS treat each build as
# a different app. That triggers:
#   * "User declined TCC" / repeated permission prompts
#   * "Zap wants to use confidential information stored in com.zap.app.apikeys"
#
# This script is safe to run multiple times. It only creates the cert
# once and adds the codesign tool to the access list.

CERT_NAME="${ZAP_SIGNING_IDENTITY:-Zap Local Signer}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

# Lets codesign use the key without a Keychain prompt on every build. macOS asks once for
# your Mac login password (the keychain's own password; it never leaves this Mac).
allow_codesign() {
  echo "==> Letting codesign use '$CERT_NAME' without asking on every build"
  echo "    Enter your Mac login password when asked."
  if ! security set-key-partition-list -S "apple-tool:,apple:,codesign:" -s -l "$CERT_NAME" "$KEYCHAIN" >/dev/null; then
    echo "WARNING: not saved. codesign will keep asking until you click 'Always Allow' once." >&2
  fi
}

# find-certificate too: if the trust step failed earlier the cert is not a valid identity,
# and without this every rerun imports another copy.
if security find-identity -v -p codesigning | grep -q "\"$CERT_NAME\"" \
  || security find-certificate -c "$CERT_NAME" >/dev/null 2>&1; then
  echo "==> Code signing identity already exists: $CERT_NAME"
  allow_codesign
  echo "    Run ./scripts/build-app.sh to use it."
  exit 0
fi

if ! command -v openssl >/dev/null 2>&1; then
  echo "ERROR: openssl is required (preinstalled on macOS)." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.cnf" <<EOF
[req]
distinguished_name = req_dn
prompt = no
x509_extensions = v3_ext

[req_dn]
CN = $CERT_NAME

[v3_ext]
basicConstraints = CA:FALSE
keyUsage = digitalSignature
extendedKeyUsage = codeSigning
EOF

echo "==> Generating self-signed code signing certificate"
openssl req -x509 -newkey rsa:2048 \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 -nodes \
  -config "$TMP_DIR/cert.cnf" >/dev/null 2>&1

# macOS `security import` only understands legacy PKCS12 algorithms
# (RC2/3DES + SHA1). Newer OpenSSL 3.x defaults to AES-256 + SHA-256,
# which makes the import fail with a misleading "wrong password" error.
# Use the legacy algorithm set explicitly so import succeeds across OS versions.
PKCS12_FLAGS=(-export
  -out "$TMP_DIR/cert.p12"
  -inkey "$TMP_DIR/key.pem"
  -in "$TMP_DIR/cert.pem"
  -name "$CERT_NAME"
  -password pass:zap
  -keypbe PBE-SHA1-3DES
  -certpbe PBE-SHA1-3DES
  -macalg sha1
)
if openssl pkcs12 -help 2>&1 | grep -q -- "-legacy"; then
  PKCS12_FLAGS+=(-legacy)
fi
openssl pkcs12 "${PKCS12_FLAGS[@]}" >/dev/null 2>&1

echo "==> Importing into login keychain"
# `-A` allows any application to use this key without per-prompt approval.
# This is fine because the key only signs your own dev builds; it has no
# Apple-recognized trust outside this Mac. Without -A, codesign hangs on
# every rebuild waiting for a Keychain GUI password prompt.
if ! security import "$TMP_DIR/cert.p12" \
  -k "$KEYCHAIN" \
  -P zap \
  -A \
  -T /usr/bin/codesign >/dev/null; then
  echo "ERROR: 'security import' failed." >&2
  echo "       This usually means OpenSSL produced a PKCS12 file your macOS" >&2
  echo "       keychain can't decode. Try installing a newer OpenSSL via Homebrew" >&2
  echo "       (brew install openssl) and rerunning this script." >&2
  exit 1
fi

echo "==> Marking certificate as trusted for code signing (no sudo)"
security add-trusted-cert -p codeSign -k "$KEYCHAIN" "$TMP_DIR/cert.pem" >/dev/null 2>&1 || \
  echo "    (Could not auto-trust. If codesign complains later, open Keychain Access," \
       "find '$CERT_NAME', and set 'Code Signing' trust to 'Always Trust'.)"

allow_codesign

echo "==> Done. Now run:  ./scripts/build-app.sh"
echo "    Zap will be signed with '$CERT_NAME', so TCC and Keychain"
echo "    grants will persist across rebuilds."
