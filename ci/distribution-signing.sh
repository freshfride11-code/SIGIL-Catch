#!/usr/bin/env bash
# Creates the Apple Distribution certificate and provisioning profile this
# account needs, straight through the App Store Connect API, so a run on a
# fresh cloud Mac signs a build without anyone owning a Mac.
#
# It also stops before the archive when the app has no record in App Store
# Connect: a registered bundle id alone cannot take an upload, and the export
# would otherwise fail after ten minutes with "App record not found".
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, set by the workflow, and an
# Admin role on that key. Leaves SIGN_PROFILE_NAME for the archive step.
#
# PROFILE_TYPE picks what the profile is for: IOS_APP_STORE (the default) for a
# TestFlight upload, or IOS_APP_ADHOC for a build an iPhone installs straight
# from a link. An Ad Hoc profile names the devices it may install on, so the
# team's registered iPhones are read here and the run stops if there are none.
#
# Every step says what it is doing and prints Apple's own answer, so a failure
# names its cause instead of ending with an exit code.
set -euo pipefail

# The token, GET and POST this script asks Apple with.
source "$(dirname "$0")/asc-api.sh"

BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:-com.allentackie.ballastergame}"
APP_NAME="${APP_NAME:-SIGIL Catch}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
PROFILE_TYPE="${PROFILE_TYPE:-IOS_APP_STORE}"
KEYCHAIN="$RUNNER_TEMP/distribution.keychain-db"
case "$PROFILE_TYPE" in
  IOS_APP_ADHOC) PROFILE_LABEL="Ad Hoc" ;;
  *) PROFILE_LABEL="App Store" ;;
esac
PROFILE_NAME="$APP_NAME $PROFILE_LABEL $BUILD_NUMBER"

# 1. A key and its request, made here, so the certificate can sign here.
say "Making a certificate request"
openssl req -new -newkey rsa:2048 -nodes \
  -keyout "$RUNNER_TEMP/distribution.key" \
  -out "$RUNNER_TEMP/distribution.csr" \
  -subj "/CN=$APP_NAME/OU=24TJHWVK8T/O=Allen Tackie" 2>/dev/null \
  || die "Could not make a key and certificate request."
CSR_JSON=$(python3 -c 'import json,sys; print(json.dumps(open(sys.argv[1]).read()))' \
  "$RUNNER_TEMP/distribution.csr")

make_token
say "Checking the API key"
api GET /users
[ -n "$(json_field "$ANSWER" data.0.id)" ] || die "The API key did not authenticate. Answer: $(head -c 400 "$ANSWER" 2>/dev/null)"

# 2. One Apple Distribution certificate, with a key made here so this run can
# sign with it. Apple allows three certificates; a fresh runner has none of its
# own keys, so the certificates earlier runs made are revoked first, every one
# Apple lists, or the account runs out of them and only a pending request is
# left to refuse every build.
say "Revoking the distribution certificates this account holds"
make_token
api GET '/certificates?filter%5BcertificateType%5D=DISTRIBUTION&limit=200'
python3 - "$ANSWER" <<'PY' > "$RUNNER_TEMP/stale-certs.txt" || true
import json, sys
try:
    for certificate in json.load(open(sys.argv[1])).get("data", []):
        print(certificate.get("id", ""))
except Exception:
    pass
PY
while read -r stale; do
  [ -n "$stale" ] || continue
  say "Revoking the distribution certificate $stale"
  make_token
  api DELETE "/certificates/$stale"
done < "$RUNNER_TEMP/stale-certs.txt"

# Apple clears a revoked certificate and its pending request a moment later, so
# the request is tried again for a while rather than stopping on its first answer.
say "Asking for an Apple Distribution certificate"
CERT_ID=""
attempt=1
while [ "$attempt" -le 4 ] && [ -z "$CERT_ID" ]; do
  make_token
  api POST /certificates \
    "{\"data\":{\"type\":\"certificates\",\"attributes\":{\"certificateType\":\"DISTRIBUTION\",\"csrContent\":$CSR_JSON}}}"
  CERT_ID=$(json_field "$ANSWER" data.id)
  if [ -z "$CERT_ID" ]; then
    say "Apple did not make it yet (attempt $attempt of 4): $(head -c 400 "$ANSWER" 2>/dev/null || true)"
    sleep 15
  fi
  attempt=$((attempt + 1))
done
[ -n "$CERT_ID" ] || die "No distribution certificate could be made. Apple kept answering that this account already has one, and every certificate it lists was revoked, so a stored certificate is the way through: export the Apple Distribution certificate with its private key from Keychain Access as a .p12 and store both secrets (SIGN_CERT_P12 and SIGN_CERT_PASSWORD)."

CERT_CONTENT=$(json_field "$ANSWER" data.attributes.certificateContent)
[ -n "$CERT_CONTENT" ] || die "The certificate came back without its content."
printf '%s' "$CERT_CONTENT" | base64 -D > "$RUNNER_TEMP/distribution.cer"
openssl x509 -inform DER -in "$RUNNER_TEMP/distribution.cer" \
  -out "$RUNNER_TEMP/distribution.pem" 2>/dev/null \
  || die "Could not read the certificate Apple issued."
say "Made the certificate $CERT_ID"

# 3. The certificate and its key in the keychain this run signs with.
say "Installing the certificate and its key"
PASSWORD="$(openssl rand -hex 16)"
security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
security default-keychain -s "$KEYCHAIN"

# macOS accepts a legacy .p12 (RC2 with an SHA-1 MAC) and refuses a modern one
# with "MAC verification failed". OpenSSL 3 makes the legacy form on request,
# so it is preferred when it is installed, and the system one is the fallback.
P12="$RUNNER_TEMP/distribution.p12"
made_p12=0
for candidate in /usr/local/opt/openssl@3/bin/openssl /opt/homebrew/opt/openssl@3/bin/openssl; do
  if [ -x "$candidate" ]; then
    say "Pairing the certificate with its key through $candidate"
    if "$candidate" pkcs12 -export -legacy \
      -inkey "$RUNNER_TEMP/distribution.key" \
      -in "$RUNNER_TEMP/distribution.pem" \
      -out "$P12" -passout pass:"$PASSWORD" 2>/dev/null; then
      made_p12=1
      break
    fi
  fi
done
if [ "$made_p12" = 0 ]; then
  say "Pairing the certificate with its key through the system openssl"
  openssl pkcs12 -export \
    -inkey "$RUNNER_TEMP/distribution.key" \
    -in "$RUNNER_TEMP/distribution.pem" \
    -out "$P12" -passout pass:"$PASSWORD" 2>/dev/null \
    || die "Could not pair the certificate with its key."
fi

imported=0
if [ -f "$P12" ] && security import "$P12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign 2>/dev/null; then
  imported=1
fi
if [ "$imported" = 0 ]; then
  # The pair is refused as a .p12; the certificate and its key go in on their own.
  say "The .p12 was refused, so the certificate and its key are imported separately"
  security import "$RUNNER_TEMP/distribution.pem" -k "$KEYCHAIN" -f pem -T /usr/bin/codesign 2>/dev/null || true
  security import "$RUNNER_TEMP/distribution.key" -k "$KEYCHAIN" -f pem -T /usr/bin/codesign 2>/dev/null || true
fi

security set-key-partition-list -S apple-tool:,apple: -s -k "$PASSWORD" "$KEYCHAIN" > /dev/null 2>&1 || true
rm -f "$P12"
say "Identities this run can sign with"
security find-identity -v -p codesigning "$KEYCHAIN" || true
security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "Apple Distribution" \
  || die "The distribution certificate could not be installed in the keychain. Identities: $(security find-identity -v -p codesigning "$KEYCHAIN" 2>&1)"

# 4. The app's own profile, using that certificate.
say "Looking up the app's bundle id"
api GET "/bundleIds?filter%5Bidentifier%5D=$BUNDLE_IDENTIFIER"
BUNDLE_ID=$(json_field "$ANSWER" data.0.id)
if [ -z "$BUNDLE_ID" ]; then
  say "Registering $BUNDLE_IDENTIFIER with Apple"
  make_token
  REGISTER_BODY=$(python3 - "$APP_NAME" "$BUNDLE_IDENTIFIER" <<'PYEOF'
import json, sys
print(json.dumps({"data": {"type": "bundleIds", "attributes": {
    "name": sys.argv[1], "platform": "IOS", "identifier": sys.argv[2]}}}))
PYEOF
)
  api POST /bundleIds "$REGISTER_BODY"
  BUNDLE_ID=$(json_field "$ANSWER" data.id)
fi
[ -n "$BUNDLE_ID" ] || die "The app ($BUNDLE_IDENTIFIER) could not be registered with Apple: $(head -c 400 "$ANSWER" 2>/dev/null)"

# 4b. A registered bundle id is not an app record. An App Store export looks the
# app up by its bundle id and stops with "App record ... not found" without one,
# so the account's records are named here, before anything is archived. An Ad
# Hoc build is installed from a link and uploaded nowhere, so it needs none.
if [ "$PROFILE_TYPE" = "IOS_APP_STORE" ]; then
  make_token
  say "Looking up the app record for $BUNDLE_IDENTIFIER"
  api GET "/apps?filter%5BbundleId%5D=$BUNDLE_IDENTIFIER&limit=1"
  APP_ID=$(json_field "$ANSWER" data.0.id)
  if [ -z "$APP_ID" ]; then
    say "App records this key can see"
    api GET '/apps?fields%5Bapps%5D=bundleId&limit=200'
    python3 - "$ANSWER" <<'PY' || true
import json, sys
try:
    for app in json.load(open(sys.argv[1])).get("data", []):
        attributes = app.get("attributes", {})
        print(f"    {attributes.get('bundleId', '?')}")
except Exception:
    pass
PY
    die "No app record uses $BUNDLE_IDENTIFIER, so the export would stop with \"App record not found\". Open App Store Connect > Apps > +, choose iOS, name it $APP_NAME, give it this bundle id and a new SKU, then run this again."
  fi
  say "App record $APP_ID is $BUNDLE_IDENTIFIER"
fi

make_token
say "Asking for an $PROFILE_LABEL profile"
# An Ad Hoc profile installs only on the iPhones the team has registered, so
# they are read here and the run stops before anything is built when none are.
DEVICES_JSON="[]"
if [ "$PROFILE_TYPE" = "IOS_APP_ADHOC" ]; then
  make_token
  say "Reading the iPhones registered with this team"
  api GET '/devices?limit=200'
  python3 - "$ANSWER" <<'PY' || true
import json, sys
try:
    devices = json.load(open(sys.argv[1])).get("data", [])
    print(f"    {len(devices)} registered device(s)")
except Exception:
    pass
PY
  DEVICES_JSON=$(python3 - "$ANSWER" <<'PY'
import json, sys
try:
    devices = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    devices = []
print(json.dumps([{"type": "devices", "id": device.get("id", "")} for device in devices]))
PY
)
  [ "$DEVICES_JSON" != "[]" ] \
    || die "No iPhone is registered with this team, so an Ad Hoc build would install nowhere. Register the phone's UDID at developer.apple.com > Certificates, Identifiers & Profiles > Devices, or run this workflow again with the udid filled in."
fi
PROFILE_BODY=$(python3 - "$PROFILE_NAME" "$PROFILE_TYPE" "$BUNDLE_ID" "$CERT_ID" "$DEVICES_JSON" <<'PY'
import json, sys
name, kind, bundle, certificate, devices = sys.argv[1:6]
relationships = {
    "bundleId": {"data": {"type": "bundleIds", "id": bundle}},
    "certificates": {"data": [{"type": "certificates", "id": certificate}]},
}
registered = json.loads(devices)
if registered:
    relationships["devices"] = {"data": registered}
print(json.dumps({
    "data": {
        "type": "profiles",
        "attributes": {"name": name, "profileType": kind},
        "relationships": relationships,
    }
}))
PY
)
api POST /profiles "$PROFILE_BODY"
PROFILE_ID=$(json_field "$ANSWER" data.id)
PROFILE_CONTENT=$(json_field "$ANSWER" data.attributes.profileContent)
[ -n "$PROFILE_ID" ] && [ -n "$PROFILE_CONTENT" ] \
  || die "No $PROFILE_LABEL profile could be made. Apple said: $(head -c 400 "$ANSWER" 2>/dev/null)"

mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
printf '%s' "$PROFILE_CONTENT" | base64 -D \
  > "$HOME/Library/MobileDevice/Provisioning Profiles/$PROFILE_ID.mobileprovision"

rm -f "$RUNNER_TEMP/distribution.key"
echo "SIGN_PROFILE_NAME=$PROFILE_NAME" >> "$GITHUB_ENV"
say "Made the profile $PROFILE_NAME for $BUNDLE_IDENTIFIER"

