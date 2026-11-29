#!/usr/bin/env bash
# Generate the DEDICATED release signing key for J3 ATV Observer.
#
# The output keystore (PKCS12, RSA 2048, 30-year certificate) is the one every
# published APK must be signed with, so builds keep installing over each other
# (same signing certificate -> in-place update; a different key would force an
# uninstall on every device first).
#
# Usage:
#   ./scripts/make_signing_key.sh [output-directory]      # default: ./keystore-out
#
# Outputs (all gitignored):
#   j3atv-release.p12   the keystore itself - KEEP THIS PRIVATE, back it up!
#   keystore.b64        base64 of the keystore, ready for the GitHub secret
#   signing.env         KEYSTORE_FILE/PASSWORD/ALIAS/KEY_PASSWORD for build.sh
#
# Then either run the printed `gh secret set ...` commands (needs a gh login
# with admin on the repo) or paste the values under
# Settings -> Secrets and variables -> Actions -> New repository secret:
#   SIGNING_KEYSTORE_BASE64   <- contents of keystore.b64
#   SIGNING_KEYSTORE_PASSWORD <- PASSWORD from signing.env
#   SIGNING_KEY_ALIAS         <- ALIAS from signing.env
#   SIGNING_KEY_PASSWORD      <- KEY_PASSWORD from signing.env
#
# Changing SIGNING_KEYSTORE_BASE64 later invalidates every installed build
# (Android refuses updates signed with a different certificate).
set -euo pipefail

OUT="${1:-keystore-out}"
mkdir -p "$OUT"

KS="$OUT/j3atv-release.p12"
ALIAS="j3atv-release"
PASSWORD="${KEYSTORE_PASSWORD:-$(openssl rand -base64 18 | tr -d '/+=')}"

if [ -s "$KS" ]; then
  echo "ERROR: $KS already exists - refusing to overwrite (a second key breaks update-over-install)."
  exit 1
fi

SUBJ="/CN=J3 ATV Observer/O=j3-atv-observer"
TMPDIR_K="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_K"' EXIT

openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 10950 \
  -subj "$SUBJ" -keyout "$TMPDIR_K/key.pem" -out "$TMPDIR_K/cert.pem" 2>/dev/null
openssl pkcs12 -export -name "$ALIAS" -inkey "$TMPDIR_K/key.pem" -in "$TMPDIR_K/cert.pem" \
  -out "$KS" -passout "pass:$PASSWORD"

openssl pkcs12 -info -in "$KS" -passin "pass:$PASSWORD" -nokeys -nocerts >/dev/null 2>&1 \
  || { echo "ERROR: generated keystore failed verification"; exit 1; }

base64 -w0 "$KS" > "$OUT/keystore.b64"
{
  echo "KEYSTORE_FILE=$(cd "$OUT" && pwd)/j3atv-release.p12"
  echo "KEYSTORE_PASSWORD=$PASSWORD"
  echo "KEY_ALIAS=$ALIAS"
  echo "KEY_PASSWORD=$PASSWORD"
} > "$OUT/signing.env"
chmod 600 "$KS" "$OUT/signing.env"

CERT_FP=$(openssl x509 -in "$TMPDIR_K/cert.pem" -noout -fingerprint -sha256 | sed 's/.*=//')
echo ""
echo "Dedicated signing key created: $KS"
echo "  certificate SHA-256: $CERT_FP  (store this - it identifies every official build)"
echo ""
echo "Next: publish it to the repository secrets (copy/paste the printed commands):"
echo "  gh secret set SIGNING_KEYSTORE_BASE64 --repo mcschummi1/j3-atv-observer < $OUT/keystore.b64"
echo "  gh secret set SIGNING_KEYSTORE_PASSWORD --repo mcschummi1/j3-atv-observer --body \"$PASSWORD\""
echo "  gh secret set SIGNING_KEY_ALIAS --repo mcschummi1/j3-atv-observer --body \"$ALIAS\""
echo "  gh secret set SIGNING_KEY_PASSWORD --repo mcschummi1/j3-atv-observer --body \"$PASSWORD\""
echo ""
echo "Local builds: source $OUT/signing.env before ./scripts/build.sh, or run build.sh"
echo "without KEYSTORE_FILE and it will keep its own dedicated key in .keystore/."
echo "BACK UP $KS - losing it means every future build must be installed as a fresh app."
