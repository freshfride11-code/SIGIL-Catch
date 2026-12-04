#!/usr/bin/env bash
# Creates the Apple Distribution certificate and App Store provisioning profile
# this account needs, straight through the App Store Connect API, so a run on a
# fresh cloud Mac signs a TestFlight build without anyone owning a Mac.
#
# It also stops before the archive when the app has no record in App Store
# Connect: a registered bundle id alone cannot take an upload, and the export
# would otherwise fail after ten minutes with "App record not found".
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, set by the workflow, and an
# Admin role on that key. Leaves SIGN_PROFILE_NAME for the archive step.
#
# Every step says what it is doing and prints Apple's own answer, so a failure
# names its cause instead of ending with an exit code.
set -euo pipefail

BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:-com.allentackie.ballastergame}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
API="https://api.appstoreconnect.apple.com/v1"
ANSWER="$RUNNER_TEMP/api.json"
TOKEN_FILE="$RUNNER_TEMP/asc-token"
KEYCHAIN="$RUNNER_TEMP/distribution.keychain-db"
PROFILE_NAME="SIGIL Catch App Store $BUILD_NUMBER"

say() { echo "▶ $*"; }
die() { echo "::error::$*"; exit 1; }

# Reads a dotted path out of a JSON file; prints nothing when it is missing.
json_field() {
  python3 - "$1" "$2" <<'PY'
import json, sys
try:
    value = json.load(open(sys.argv[1]))
    for part in sys.argv[2].split("."):
        value = value[int(part)] if part.isdigit() else value.get(part, {})
    print(value if isinstance(value, (str, int, float)) else "")
except Exception:
    print("")
PY
}

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

# A JWS ES256 signature is the raw r||s pair, not the DER sequence openssl
# writes, so the two integers are unpicked and padded to 32 bytes each.
der_to_raw() {
  python3 - "$1" <<'PY'
import base64, sys
der = open(sys.argv[1], "rb").read()
if not der or der[0] != 0x30:
    sys.exit(1)
i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
values = []
while len(values) < 2 and i < len(der):
    if der[i] != 0x02:
        break
    i += 1
    length = der[i]
    i += 1
    values.append(int.from_bytes(der[i:i + length], "big"))
    i += length
if len(values) != 2:
    sys.exit(1)
raw = b"".join(v.to_bytes(32, "big") for v in values)
print(base64.urlsafe_b64encode(raw).decode().rstrip("="))
PY
}

make_token() {
  local now exp header payload signature
  now=$(date +%s)
  exp=$((now + 900))
  header=$(printf '{"alg":"ES256","kid":"%s","typ":"JWT"}' "$ASC_KEY_ID" | b64url)
  payload=$(printf '{"iss":"%s","iat":%s,"exp":%s,"aud":"appstoreconnect-v1"}' \
    "$ASC_ISSUER_ID" "$now" "$exp" | b64url)
  printf '%s.%s' "$header" "$payload" \
    | openssl dgst -sha256 -sign "$ASC_KEY_PATH" 2>/dev/null \
    > "$RUNNER_TEMP/token.sig" \
    || die "Could not sign the API token with the key at ASC_KEY_PATH."
  signature=$(der_to_raw "$RUNNER_TEMP/token.sig") || die "The token signature is not a valid ES256 one."
  [ -n "$signature" ] || die "The API token signature came out empty."
  printf '%s.%s.%s' "$header" "$payload" "$signature" > "$TOKEN_FILE"
}

# Calls the API, keeping the answer in $ANSWER and printing the status.
api() {
  local method="$1" path="$2" body="${3:-}" code
  local args=(-sS -o "$ANSWER" -w '%{http_code}' -X "$method" "$API$path"
    -H "Authorization: Bearer $(cat "$TOKEN_FILE")")
  if [ -n "$body" ]; then
    args+=(-H "Content-Type: application/json" -d "$body")
  fi
  code=$(curl "${args[@]}" || true)
  say "$method $path → ${code:-no answer}"
  if [ "${code:0:1}" != "2" ]; then
    head -c 2000 "$ANSWER" 2>/dev/null || true
    echo
  fi
}

# 1. A key and its request, made here, so the certificate can sign here.
say "Making a certificate request"
openssl req -new -newkey rsa:2048 -nodes \
  -keyout "$RUNNER_TEMP/distribution.key" \
  -out "$RUNNER_TEMP/distribution.csr" \
  -subj "/CN=SIGIL Catch/OU=24TJHWVK8T/O=Allen Tackie" 2>/dev/null \
  || die "Could not make a key and certificate request."
CSR_JSON=$(python3 -c 'import json,sys; print(json.dumps(open(sys.argv[1]).read()))' \
  "$RUNNER_TEMP/distribution.csr")

make_token
say "Checking the API key"
api GET /users
[ -n "$(json_field "$ANSWER" data.0.id)" ] || die "The API key did not authenticate. Answer: $(head -c 400 "$ANSWER" 2>/dev/null)"

# 2. One Apple Distribution certificate. Apple allows three, so a certificate an
# earlier run made, whose key is gone, is revoked when all three are used up.
say "Asking for an Apple Distribution certificate"
api POST /certificates \
  "{\"data\":{\"type\":\"certificates\",\"attributes\":{\"certificateType\":\"DISTRIBUTION\",\"csrContent\":$CSR_JSON}}}"
chmod 600 "$RUNNER_TEMP/distribution.key"
CERT_ID=$(json_field "$ANSWER" data.id)

if [ -z "$CERT_ID" ]; then
  OLD=$(head -c 2000 "$ANSWER" 2>/dev/null || true)
  make_token
  # The filter takes a value: filter[certificateType]=DISTRIBUTION, not the
  # type appended to the key, which Apple answers with a 400.
  api GET '/certificates?filter%5BcertificateType%5D=DISTRIBUTION&limit=200'
  STALE=$(json_field "$RUNNER_TEMP/api.json" data.0.id)
  [ -n "$STALE" ] || die "No distribution certificate could be made. Apple said: $OLD"
  say "Revoking the current distribution certificate $STALE"
  api DELETE "/certificates/$STALE"
  make_token
  api POST /certificates \
    "{\"data\":{\"type\":\"certificates\",\"attributes\":{\"certificateType\":\"DISTRIBUTION\",\"csrContent\":$CSR_JSON}}}"
  CERT_ID=$(json_field "$RUNNER_TEMP/api.json" data.id)
  [ -n "$CERT_ID" ] || die "No distribution certificate could be made. Apple said: $(head -c 500 "$RUNNER_TEMP/api.json" 2>/dev/null)"
fi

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

# 4. The app's own App Store profile, using that certificate.
say "Looking up the app's bundle id"
api GET "/bundleIds?filter%5Bidentifier%5D=$BUNDLE_IDENTIFIER"
BUNDLE_ID=$(json_field "$ANSWER" data.0.id)
[ -n "$BUNDLE_ID" ] || die "The app ($BUNDLE_IDENTIFIER) is not in App Store Connect: $(head -c 400 "$ANSWER" 2>/dev/null)"

# 4b. A registered bundle id is not an app record. The export looks the app
# up by its bundle id and stops with "App record ... not found" without one,
# so the account's records are named here, before anything is archived.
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
  die "No app record uses $BUNDLE_IDENTIFIER, so the export would stop with \"App record not found\". Open App Store Connect > Apps > +, choose iOS, name it Ballaster, give it this bundle id and a new SKU, then run this again."
fi
say "App record $APP_ID is $BUNDLE_IDENTIFIER"

make_token
say "Asking for an App Store profile"
api POST /profiles \
  "{\"data\":{\"type\":\"profiles\",\"attributes\":{\"name\":\"$PROFILE_NAME\",\"profileType\":\"IOS_APP_STORE\"},\"relationships\":{\"bundleId\":{\"data\":{\"type\":\"bundleIds\",\"id\":\"$BUNDLE_ID\"}},\"certificates\":{\"data\":[{\"type\":\"certificates\",\"id\":\"$CERT_ID\"}]}}}}"
PROFILE_ID=$(json_field "$ANSWER" data.id)
PROFILE_CONTENT=$(json_field "$ANSWER" data.attributes.profileContent)
[ -n "$PROFILE_ID" ] && [ -n "$PROFILE_CONTENT" ] \
  || die "No App Store profile could be made. Apple said: $(head -c 400 "$ANSWER" 2>/dev/null)"

mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
printf '%s' "$PROFILE_CONTENT" | base64 -D \
  > "$HOME/Library/MobileDevice/Provisioning Profiles/$PROFILE_ID.mobileprovision"

rm -f "$RUNNER_TEMP/distribution.key"
echo "SIGN_PROFILE_NAME=$PROFILE_NAME" >> "$GITHUB_ENV"
say "Made the profile $PROFILE_NAME for $BUNDLE_IDENTIFIER"
