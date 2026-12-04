#!/usr/bin/env bash
# The App Store Connect API, shared by the scripts in this folder: one signed
# token from the account's key, and a GET and POST that keep Apple's answer in
# $ANSWER and print the status Apple gave.
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, and an Admin role on that
# key. A script starts with `set -euo pipefail`, then sources this file.

API="https://api.appstoreconnect.apple.com/v1"
ANSWER="${ANSWER:-$RUNNER_TEMP/api.json}"
TOKEN_FILE="${TOKEN_FILE:-$RUNNER_TEMP/asc-token}"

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
