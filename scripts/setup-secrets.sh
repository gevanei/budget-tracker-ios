#!/usr/bin/env bash
# One-time setup for TestFlight builds of Budget Tracker. Saves the six GitHub secrets
# the TestFlight workflow needs. Run in Git Bash:
#
#     bash ~/Downloads/budget-tracker-secrets.sh
#
# It reuses the Apple Distribution certificate made for Nextline (one certificate signs
# every app on the account) and asks you for two things:
#   1. the password of that signing certificate (the one you chose for Nextline), and
#   2. the Issuer ID (App Store Connect > Users and Access > Integrations >
#      App Store Connect API > the "Copy" link next to Issuer ID).
# The values go straight to the repo's encrypted GitHub secrets. Nothing is printed.
#
# Needs Git for Windows (for openssl) and the GitHub CLI, signed in with: gh auth login
# Expects (or set the variable in brackets):
#   Downloads/Prompter/Prompter/signing/dist.key and dist.p12   [SIGNING_DIR]
#   Downloads/distribution.cer                                  [CER]      only if dist.p12 is missing
#   Downloads/Budget_Tracker_App_Store.mobileprovision          [PROFILE]  provisioning profile
#   Downloads/AuthKey_<KEY_ID>.p8                               [P8]       App Store Connect API key
set -euo pipefail

REPO="${REPO:-gevanei/budget-tracker-ios}"
KEY_ID="${KEY_ID:-J8R2Q975U3}"
DOWNLOADS="${DOWNLOADS:-$HOME/Downloads}"
SIGNING_DIR="${SIGNING_DIR:-$DOWNLOADS/Prompter/Prompter/signing}"

die() { echo "ERROR: $*" >&2; exit 1; }
# Newest file matching a pattern, so "name (1).ext" from a second download works too.
newest() { ls -t "$@" 2>/dev/null | head -n 1 || true; }
base64_one_line() { base64 -w0 "$1" 2>/dev/null || base64 "$1" | tr -d '\n'; }

CER="${CER:-$(newest "$DOWNLOADS"/distribution*.cer)}"
PROFILE="${PROFILE:-$(newest "$DOWNLOADS"/Budget_Tracker_App_Store*.mobileprovision)}"
P8="${P8:-$(newest "$DOWNLOADS"/AuthKey_"$KEY_ID"*.p8)}"
P12="$SIGNING_DIR/dist.p12"

# --- Check everything is in place before asking for anything -------------------
command -v openssl >/dev/null || die "openssl not found. Install Git for Windows and run this in Git Bash."
command -v gh >/dev/null || die "GitHub CLI not found. Install it (winget install GitHub.cli), then run: gh auth login"
gh auth status >/dev/null 2>&1 || die "The GitHub CLI is not signed in. Run: gh auth login"
[ -n "$PROFILE" ] && [ -f "$PROFILE" ] || die "No Budget_Tracker_App_Store.mobileprovision in $DOWNLOADS. Download it at developer.apple.com > Profiles."
[ -n "$P8" ] && [ -f "$P8" ] || die "No AuthKey_$KEY_ID.p8 in $DOWNLOADS."
grep -q "BEGIN PRIVATE KEY" "$P8" || die "$P8 does not look like an App Store Connect key file."
grep -a -q "com.gavany.budgettracker" "$PROFILE" || die "$PROFILE is not the profile for com.gavany.budgettracker."
if [ ! -f "$P12" ]; then
  [ -f "$SIGNING_DIR/dist.key" ] || die "Neither dist.p12 nor dist.key found in $SIGNING_DIR."
  [ -n "$CER" ] && [ -f "$CER" ] || die "No distribution.cer in $DOWNLOADS. Download it at developer.apple.com > Certificates."
fi

echo "Using:"
echo "  signing      $SIGNING_DIR"
echo "  profile      $PROFILE"
echo "  API key      $P8"
echo "  repository   $REPO"
echo

# --- Password and .p12 ---------------------------------------------------------
if [ -f "$P12" ]; then
  read -r -s -p "Password of the signing certificate (the one you chose for Nextline): " pw; echo
  P12_PW="$pw" openssl pkcs12 -in "$P12" -passin env:P12_PW -noout 2>/dev/null \
    || die "That password does not open $P12."
else
  openssl x509 -inform DER -in "$CER" -out "$SIGNING_DIR/dist.pem"
  cert_modulus="$(openssl x509 -in "$SIGNING_DIR/dist.pem" -noout -modulus)"
  key_modulus="$(openssl rsa -in "$SIGNING_DIR/dist.key" -noout -modulus 2>/dev/null)"
  [ "$cert_modulus" = "$key_modulus" ] || die "That certificate was not made from $SIGNING_DIR/dist.key."
  while :; do
    read -r -s -p "Choose a password for the signing certificate: " pw; echo
    read -r -s -p "Type it again: " pw2; echo
    if [ -z "$pw" ]; then echo "The password can't be empty."; continue; fi
    if [ "$pw" = "$pw2" ]; then break; fi
    echo "Those didn't match. Try again."
  done
  # 3DES/SHA1 so macOS's keychain can import it (OpenSSL 3's default AES p12 can fail there).
  P12_PW="$pw" openssl pkcs12 -export -inkey "$SIGNING_DIR/dist.key" -in "$SIGNING_DIR/dist.pem" -out "$P12" \
    -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 -passout env:P12_PW
  echo "Created $P12"
fi

# --- Issuer ID -----------------------------------------------------------------
read -r -p "Issuer ID (paste it from App Store Connect): " issuer
# Keep only the ID itself, in case the paste brought terminal paste markers or spaces with it.
issuer="$(printf '%s' "$issuer" | sed -E $'s/\x1b?\\[20[01]~//g' | tr -cd '0-9a-fA-F-')"
[[ "$issuer" =~ ^[0-9a-fA-F-]{36}$ ]] || die "That doesn't look like an Issuer ID (36 characters, like 12345678-abcd-1234-abcd-123456789abc)."

# --- Save the six secrets (values are piped, never shown) ----------------------
echo
echo "Saving six secrets to $REPO ..."
base64_one_line "$P12"     | gh secret set DIST_CERT_P12_BASE64 -R "$REPO"
printf '%s' "$pw"          | gh secret set DIST_CERT_P12_PASSWORD -R "$REPO"
base64_one_line "$PROFILE" | gh secret set PROFILE_BASE64 -R "$REPO"
printf '%s' "$KEY_ID"      | gh secret set ASC_KEY_ID -R "$REPO"
printf '%s' "$issuer"      | gh secret set ASC_ISSUER_ID -R "$REPO"
gh secret set ASC_PRIVATE_KEY -R "$REPO" < "$P8"
unset pw pw2

echo
echo "Done. Secrets now in $REPO:"
gh secret list -R "$REPO"
