#!/usr/bin/env bash
# Registers the app's capabilities with Apple, so the App Store profile the next
# step makes can carry the entitlements the app asks for.
#
# It exists for the Group Activities capability the game's SharePlay uses: the
# App Store Connect API has no name for it in its list of capability types, so
# the one client that can add it is Xcode. The app is built once for a device
# here with automatic signing, and Xcode registers every capability the app
# declares on its bundle id and makes a profile that carries them.
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, set by the workflow, and an
# Admin role on that key. Apple allows only a few certificates of each kind and
# a cloud Mac that has finished has none of their keys, so the development
# certificates Apple lists are revoked first, every one of them.
#
# The build here is only to register the capabilities: what it makes is dropped.
set -euo pipefail

source "$(dirname "$0")/asc-api.sh"

PROJECT="${PROJECT:-SIGIL Catch.xcodeproj}"
SCHEME="${SCHEME:-Ballaster}"
TEAM_ID="${TEAM_ID:-24TJHWVK8T}"
LOG="$RUNNER_TEMP/capabilities.log"

say "Revoking the development certificates this account holds"
make_token
api GET '/certificates?filter%5BcertificateType%5D=DEVELOPMENT&limit=200'
while read -r stale; do
  [ -n "$stale" ] || continue
  say "Revoking the development certificate $stale"
  make_token
  api DELETE "/certificates/$stale"
done < <(python3 - "$ANSWER" <<'PY'
import json, sys
try:
    for certificate in json.load(open(sys.argv[1])).get("data", []):
        print(certificate.get("id", ""))
except Exception:
    pass
PY
)

say "Registering the app's capabilities through Xcode"
set -o pipefail
xcodebuild build \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Debug \
  -destination "generic/platform=iOS" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$ASC_KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
  -derivedDataPath "$RUNNER_TEMP/capabilities-dd" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  2>&1 | tee "$LOG" | grep -E "error:|Capabilit|provisioning|BUILD (SUCCEEDED|FAILED)" || true
grep -q "BUILD SUCCEEDED" "$LOG" \
  || die "The app's capabilities could not be registered. Xcode said: $(grep -E 'error:' "$LOG" | head -5 | tr '\n' ' ')"
say "The app's capabilities are registered"
