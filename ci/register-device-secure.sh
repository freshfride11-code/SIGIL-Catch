#!/usr/bin/env bash
# Registers an iPhone UDID with this Apple team through the App Store Connect
# API, without the UDID appearing in this public repository or its run logs.
#
# An EC key pair is derived from the ASC_KEY_P8 secret; the private half is
# made inside the runner and never leaves it. With no cipher file present,
# the public half is committed to ci/register-device-pubkey.txt. A UDID
# encrypted to that public key (ECDH P-256, AES-256-CBC, HMAC-SHA256) is
# committed as ci/register-device-cipher.txt; this script then decrypts it,
# registers the device, deletes the cipher file, and commits a redacted
# result: device count, names, and the last 4 characters of each UDID.
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH and ASC_KEY_P8, set by the
# workflow, and an Admin role on that key.
set -euo pipefail

source "$(dirname "$0")/asc-api.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CIPHER="$ROOT/ci/register-device-cipher.txt"
PUBKEY_FILE="$ROOT/ci/register-device-pubkey.txt"
RESULT_FILE="$ROOT/ci/register-device-result.txt"
WORK="$RUNNER_TEMP/register-device"
mkdir -p "$WORK"
chmod 700 "$WORK"

# 1. Derive the EC private key from the ASC secret. The scalar is
# SHA-256 of a fixed label plus the secret, mapped into the P-256 range,
# written as a SEC1 ECPrivateKey so openssl can use it directly.
python3 - "$WORK/private.pem" <<'PY'
import base64, hashlib, os, sys

n = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
secret = os.environ.get("ASC_KEY_P8", "")
if not secret:
    sys.exit("ASC_KEY_P8 is not set")
digest = hashlib.sha256(b"sigil-register-device-v1:" + secret.encode()).digest()
scalar = int.from_bytes(digest, "big") % (n - 1) + 1
# SEC1: SEQUENCE { INTEGER 1, OCTET STRING scalar, [0] OID prime256v1 }
oid = bytes.fromhex("06082a8648ce3d030107")
body = b"\x02\x01\x01" + b"\x04\x20" + scalar.to_bytes(32, "big") \
    + b"\xa0" + bytes([len(oid)]) + oid
der = b"\x30" + bytes([len(body)]) + body
pem = base64.encodebytes(der).decode()
with open(sys.argv[1], "w") as f:
    f.write("-----BEGIN EC PRIVATE KEY-----\n" + pem
            + "-----END EC PRIVATE KEY-----\n")
PY
chmod 600 "$WORK/private.pem"
openssl ec -in "$WORK/private.pem" -pubout -out "$WORK/public.pem" 2>/dev/null \
  || die "Could not derive the public key."

commit_back() {
  local message="$1"
  cd "$ROOT"
  git config user.name "github-actions[bot]"
  git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  local file
  for file in ci/register-device-pubkey.txt ci/register-device-result.txt \
      ci/register-device-cipher.txt ci/register-device-request.txt; do
    git add -A -- "$file" 2>/dev/null || true
  done
  if git diff --cached --quiet; then
    say "Nothing to commit back."
    return 0
  fi
  git commit -m "$message [skip ci]" >/dev/null
  local attempt
  for attempt in 1 2 3 4 5; do
    if git pull --rebase origin main >/dev/null 2>&1 && git push origin main >/dev/null 2>&1; then
      say "Committed back: $message"
      return 0
    fi
    sleep 5
  done
  die "Could not push the result back to the repository."
}

# 2. No cipher file: publish the public key and stop.
if [ ! -s "$CIPHER" ]; then
  {
    echo "# Public key for encrypting a device UDID to this team."
    echo "# Derived from the ASC secret inside the runner; the private half"
    echo "# never leaves it. See .github/workflows/register-device.yml."
    cat "$WORK/public.pem"
  } > "$PUBKEY_FILE"
  say "Publishing the public key."
  commit_back "Register-device: publish public key"
  exit 0
fi

# 3. Decrypt the cipher file: ephemeral public key, IV, ciphertext, MAC,
# each base64 on its own labelled line. Nothing decrypted is printed.
python3 - "$CIPHER" "$WORK" <<'PY'
import base64, sys
fields = {}
for line in open(sys.argv[1]):
    if "=" in line:
        key, value = line.strip().split("=", 1)
        fields[key] = base64.b64decode(value)
for name in ("ephemeral_pubkey", "iv", "ciphertext", "mac"):
    if name not in fields:
        sys.exit(f"Cipher file is missing {name}")
    open(f"{sys.argv[2]}/{name}.bin", "wb").write(fields[name])
PY
openssl pkeyutl -derive -inkey "$WORK/private.pem" \
  -peerkey "$WORK/ephemeral_pubkey.bin" -out "$WORK/shared.bin" 2>/dev/null \
  || die "Could not derive the shared secret; the cipher file may be for an old key."
python3 - "$WORK" <<'PY'
import hashlib, hmac, sys
work = sys.argv[1]
shared = open(f"{work}/shared.bin", "rb").read()
iv = open(f"{work}/iv.bin", "rb").read()
ciphertext = open(f"{work}/ciphertext.bin", "rb").read()
mac = open(f"{work}/mac.bin", "rb").read()
mac_key = hashlib.sha256(b"sigil-register-device-mac:" + shared).digest()
expected = hmac.new(mac_key, iv + ciphertext, hashlib.sha256).digest()
if not hmac.compare_digest(mac, expected):
    sys.exit("Cipher file MAC does not verify; refusing to decrypt.")
enc_key = hashlib.sha256(b"sigil-register-device-enc:" + shared).digest()
open(f"{work}/enc-key.hex", "w").write(enc_key.hex())
open(f"{work}/iv.hex", "w").write(iv.hex())
PY
openssl enc -d -aes-256-cbc -in "$WORK/ciphertext.bin" \
  -out "$WORK/plain.json" -K "$(cat "$WORK/enc-key.hex")" \
  -iv "$(cat "$WORK/iv.hex")" 2>/dev/null \
  || die "Could not decrypt the cipher file."
chmod 600 "$WORK/plain.json"

# 4. Register the device, matching against the team's device list locally so
# the UDID never appears in a request path printed to the log.
read -r DEVICE_NAME DEVICE_UDID LAST4 <<EOF
$(python3 - "$WORK/plain.json" <<'PY'
import json, re, sys
plain = json.load(open(sys.argv[1]))
name = re.sub(r"[^A-Za-z0-9 .'-]", "", str(plain.get("name", ""))).strip()
udid = re.sub(r"[^0-9A-Fa-f]", "", str(plain.get("udid", ""))).upper()
if len(udid) not in (24, 40):
    sys.exit("Decrypted UDID has the wrong length.")
print(name.replace(" ", "_") or "iPhone", udid, udid[-4:])
PY
)
EOF
DEVICE_NAME="${DEVICE_NAME//_/ }"
say "Registering a device ending $LAST4 as '$DEVICE_NAME'."

list_devices() {
  make_token
  api GET '/devices?limit=200'
  cp "$ANSWER" "$1"
}

list_devices "$WORK/devices-before.json"
ALREADY=$(python3 - "$WORK/devices-before.json" "$DEVICE_UDID" <<'PY'
import json, re, sys
try:
    devices = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    devices = []
target = sys.argv[2]
found = any(
    re.sub(r"[^0-9A-Fa-f]", "", d.get("attributes", {}).get("udid", "")).upper() == target
    for d in devices)
print("yes" if found else "no")
PY
)

STATUS="already registered"
if [ "$ALREADY" = "no" ]; then
  BODY=$(python3 - "$DEVICE_NAME" "$DEVICE_UDID" <<'PY'
import json, sys
print(json.dumps({"data": {"type": "devices", "attributes": {
    "name": sys.argv[1], "platform": "IOS", "udid": sys.argv[2]}}}))
PY
)
  make_token
  api POST /devices "$BODY"
  [ -n "$(json_field "$ANSWER" data.id)" ] \
    || die "Apple did not register the device ending $LAST4. It said: $(head -c 400 "$ANSWER" 2>/dev/null)"
  STATUS="registered"
fi
say "Device ending $LAST4: $STATUS."

# 5. Redacted result: count, names with any long hex run cut to its last 4,
# platform, status, UDID last 4. Then the cipher file is removed.
list_devices "$WORK/devices-after.json"
python3 - "$WORK/devices-after.json" "$RESULT_FILE" "$STATUS" "$LAST4" <<'PY'
import datetime, json, re, sys
try:
    devices = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    devices = []

def redact(text):
    return re.sub(r"[0-9A-Fa-f]{8,}",
                  lambda m: "..." + m.group(0)[-4:], str(text or ""))

lines = [
    f"checked_utc={datetime.datetime.now(datetime.timezone.utc):%Y-%m-%dT%H:%M:%SZ}",
    f"device_ending_{sys.argv[4]}={sys.argv[3]}",
    f"registered_device_count={len(devices)}",
]
for device in devices:
    attrs = device.get("attributes", {})
    udid = re.sub(r"[^0-9A-Fa-f]", "", attrs.get("udid", ""))
    lines.append(
        "device name={!r} platform={} status={} udid_last4={}".format(
            redact(attrs.get("name", "?")),
            attrs.get("platform", "?"),
            attrs.get("status", "?"),
            udid[-4:] if udid else "?"))
open(sys.argv[2], "w").write("\n".join(lines) + "\n")
print("\n".join(lines))
PY
rm -f "$CIPHER" "$ROOT/ci/register-device-request.txt" \
  "$WORK/plain.json" "$WORK/shared.bin" "$WORK/enc-key.hex"
commit_back "Register-device: device ending $LAST4 $STATUS, redacted result"
