#!/usr/bin/env bash
# Creates the Apple Distribution certificate and App Store provisioning profile
# this account needs, straight through the App Store Connect API, so a run on a
# fresh cloud Mac signs a TestFlight build without anyone owning a Mac.
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, set by the workflow, and an
# Admin role on that key. Leaves SIGN_PROFILE_NAME for the archive step.
set -euo pipefail

BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:-com.allentackie.ballaster}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
API="https://api.appstoreconnect.apple.com/v1"
TOKEN_FILE="$RUNNER_TEMP/asc-token"
KEYCHAIN="$RUNNER_TEMP/distribution.keychain-db"
PROFILE_NAME="SIGIL Catch App Store $BUILD_NUMBER"

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

make_token() {
  local now exp header payload signature
  now=$(date +%s)
  exp=$((now + 900))
  header=$(printf '{"alg":"ES256","kid":"%s","typ":"JWT"}' "$ASC_KEY_ID" | b64url)
  payload=$(printf '{"iss":"%s","iat":%s,"exp":%s,"aud":"appstoreconnect-v1"}' \
    "$ASC_ISSUER_ID" "$now" "$exp" | b64url)
  signature=$(printf '%s.%s' "$header" "$payload" \
    | openssl dgst -sha256 -sign "$ASC_KEY_PATH" | b64url)
  printf '%s.%s.%s' "$header" "$payload" "$signature" > "$TOKEN_FILE"
}

api() {
  local method="$1" path="$2" body="${3:-}"
  local args=(-sS -X "$method" "$API$path" -H "Authorization: Bearer $(cat "$TOKEN_FILE")")
  if [ -n "$body" ]; then
    args+=(-H "Content-Type: application/json" -d "$body")
  fi
  curl "${args[@]}"
}

json_field() {
  python3 -c 'import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))' "$1" 2>/dev/null
}

# 1. A key and its request, made here, so the certificate can sign here.
openssl req -new -newkey rsa:2048 -nodes \
  -keyout "$RUNNER_TEMP/distribution.key" \
  -out "$RUNNER_TEMP/distribution.csr" \
  -subj "/CN=SIGIL Catch/OU=24TJHWVK8T/O=Allen Tackie" 2>/dev/null

CSR_JSON=$(python3 -c 'import json,sys; print(json.dumps(open(sys.argv[1]).read()))' \
  "$RUNNER_TEMP/distribution.csr")

# 2. One Apple Distribution certificate for that request. Apple allows three,
# so one that is only ever used by a run whose key is gone is revoked first.
make_token
CERT_JSON=$(api POST /certificates \
  "{\"data\":{\"type\":\"certificates\",\"attributes\":{\"certificateType\":\"DISTRIBUTION\",\"csrContent\":$CSR_JSON}}}")

CERT_ID=$(printf '%s' "$CERT_JSON" | json_field 'd["data"]["id"]')
if [ -z "$CERT_ID" ]; then
  echo "Could not create a distribution certificate: $CERT_JSON"
  OLD=$(api GET '/certificates?filter%5BcertificateType%5DDISTRIBUTION&limit=1' \
    | json_field 'd["data"][0]["id"]')
  if [ -n "$OLD" ]; then
    echo "Revoking the stale distribution certificate $OLD"
    api DELETE "/certificates/$OLD" > /dev/null || true
    make_token
    CERT_JSON=$(api POST /certificates \
      "{\"data\":{\"type\":\"certificates\",\"attributes\":{\"certificateType\":\"DISTRIBUTION\",\"csrContent\":$CSR_JSON}}}")
    CERT_ID=$(printf '%s' "$CERT_JSON" | json_field 'd["data"]["id"]')
  fi
fi

if [ -z "$CERT_ID" ]; then
  echo "::error::No Apple Distribution certificate could be made: $CERT_JSON"
  exit 1
fi

CERT_CONTENT=$(printf '%s' "$CERT_JSON" | json_field 'd["data"]["attributes"]["certificateContent"]')
printf '%s' "$CERT_CONTENT" | base64 -D > "$RUNNER_TEMP/distribution.cer"
openssl x509 -inform DER -in "$RUNNER_TEMP/distribution.cer" \
  -out "$RUNNER_TEMP/distribution.pem" 2>/dev/null

# 3. The certificate and its key in the keychain this run signs with.
PASSWORD="$(openssl rand -hex 16)"
security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
security default-keychain -s "$KEYCHAIN"
security import "$RUNNER_TEMP/distribution.key" -k "$KEYCHAIN" -T /usr/bin/codesign
openssl pkcs12 -export \
  -inkey "$RUNNER_TEMP/distribution.key" \
  -in "$RUNNER_TEMP/distribution.pem" \
  -out "$RUNNER_TEMP/distribution.p12" \
  -passout pass:"$PASSWORD"
security import "$RUNNER_TEMP/distribution.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASSWORD" "$KEYCHAIN" > /dev/null
rm -f "$RUNNER_TEMP/distribution.p12" "$RUNNER_TEMP/distribution.key"
security find-identity -v -p codesigning "$KEYCHAIN"

# 4. The app's own App Store profile, using that certificate.
BUNDLE_ID=$(api GET "/bundleIds?filter%5Bidentifier%5D=$BUNDLE_IDENTIFIER" \
  | json_field 'd["data"][0]["id"]')
if [ -z "$BUNDLE_ID" ]; then
  echo "::error::The app ($BUNDLE_IDENTIFIER) is not registered in App Store Connect."
  exit 1
fi

make_token
PROFILE_JSON=$(api POST /profiles \
  "{\"data\":{\"type\":\"profiles\",\"attributes\":{\"name\":\"$PROFILE_NAME\",\"profileType\":\"IOS_APP_STORE\"},\"relationships\":{\"bundleId\":{\"data\":{\"type\":\"bundleIds\",\"id\":\"$BUNDLE_ID\"}},\"certificates\":{\"data\":[{\"type\":\"certificates\",\"id\":\"$CERT_ID\"}]}}}}")

PROFILE_ID=$(printf '%s' "$PROFILE_JSON" | json_field 'd["data"]["id"]')
PROFILE_CONTENT=$(printf '%s' "$PROFILE_JSON" | json_field 'd["data"]["attributes"]["profileContent"]')
if [ -z "$PROFILE_ID" ] || [ -z "$PROFILE_CONTENT" ]; then
  echo "::error::No App Store profile could be made: $PROFILE_JSON"
  exit 1
fi

mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
printf '%s' "$PROFILE_CONTENT" | base64 -D \
  > "$HOME/Library/MobileDevice/Provisioning Profiles/$PROFILE_ID.mobileprovision"

echo "SIGN_PROFILE_NAME=$PROFILE_NAME" >> "$GITHUB_ENV"
echo "Made the certificate $CERT_ID and the profile $PROFILE_NAME"
