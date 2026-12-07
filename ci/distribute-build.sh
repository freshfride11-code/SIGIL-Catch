#!/usr/bin/env bash
# Puts the build this run uploaded in the app's internal testing group, so
# TestFlight offers it to the testers and emails them an invitation. A build
# that is only uploaded is processed but attached to no group: nothing appears
# in TestFlight, and no email is sent, until it is added to one.
#
# Apple processes an upload for five to thirty minutes, so this waits for the
# build to be valid first. It warns and stops without failing when the build
# or a group is not there yet: the upload itself succeeded.
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, set by the workflow.
set -euo pipefail

source "$(dirname "$0")/asc-api.sh"

BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:-com.allentackie.ballastergame}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
WAIT_ATTEMPTS="${WAIT_ATTEMPTS:-30}"
WAIT_SECONDS="${WAIT_SECONDS:-30}"

make_token
say "Checking the API key"
api GET /users
[ -n "$(json_field "$ANSWER" data.0.id)" ] \
  || die "The API key did not authenticate. Answer: $(head -c 400 "$ANSWER" 2>/dev/null)"

say "Looking up the app record for $BUNDLE_IDENTIFIER"
api GET "/apps?filter%5BbundleId%5D=$BUNDLE_IDENTIFIER&limit=1"
APP_ID=$(json_field "$ANSWER" data.0.id)
[ -n "$APP_ID" ] \
  || die "No app record uses $BUNDLE_IDENTIFIER. Create it in App Store Connect > Apps, then run this again."

say "Looking up the internal testing group"
api GET "/betaGroups?filter%5Bapp%5D=$APP_ID&filter%5BisInternalGroup%5D=true&limit=200"
GROUP_ID=$(json_field "$ANSWER" data.0.id)
if [ -z "$GROUP_ID" ]; then
  echo "::warning::The app has no internal testing group, so there is nobody to offer a build to. In App Store Connect > the app > TestFlight, add a group under Internal Testing, invite yourself, then run this workflow again."
  exit 0
fi
say "Group $GROUP_ID takes internal testers"

# TestFlight mails the address on the tester's Apple ID, so the address is
# printed here: an invitation sent to an address nobody reads looks exactly
# like an invitation that was never sent.
say "Testers in the group, and the address Apple mails"
api GET "/betaGroups/$GROUP_ID/betaTesters?limit=200"
TESTERS=$(python3 - "$ANSWER" <<'PY'
import json, sys
try:
    testers = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    testers = []
for tester in testers:
    attributes = tester.get("attributes", {})
    name = " ".join(filter(None, [attributes.get("firstName"), attributes.get("lastName")]))
    print(f"    {attributes.get('email', '?')} — {name or 'no name'} — invited by {attributes.get('inviteType', '?')}")
print(f"    {len(testers)} tester(s)")
PY
)
echo "$TESTERS"
if printf '%s' "$TESTERS" | grep -q "    0 tester(s)"; then
  echo "::warning::The group has no testers, so nothing is offered and no email is sent. In App Store Connect > the app > TestFlight > Internal Testing > the group, click Invite Testers and add the Apple ID."
fi

# Apple processes an upload before it can be added to a group, so the build is
# waited for instead of looked for once.
say "Waiting for build $BUILD_NUMBER to be processed"
BUILD_ID=""
STATE=""
for attempt in $(seq 1 "$WAIT_ATTEMPTS"); do
  api GET "/builds?filter%5Bapp%5D=$APP_ID&filter%5Bversion%5D=$BUILD_NUMBER&limit=1"
  BUILD_ID=$(json_field "$ANSWER" data.0.id)
  STATE=$(json_field "$ANSWER" data.0.attributes.processingState)
  case "$STATE" in
    VALID) break ;;
  esac
  BUILD_ID=""
  say "Not processed yet ($STATE): waiting ${WAIT_SECONDS}s, attempt $attempt of $WAIT_ATTEMPTS"
  sleep "$WAIT_SECONDS"
done
if [ -z "$BUILD_ID" ]; then
  echo "::warning::Build $BUILD_NUMBER is not processed yet, so it was not offered to testers. It appears under App Store Connect > the app > TestFlight in five to thirty minutes; run this workflow again then, or add it to the group by hand."
  exit 0
fi
say "Build $BUILD_ID is ready to test"

# Reads the group's builds and says whether this one is among them.
has_build() {
  python3 - "$1" "$2" <<'PY'
import json, sys
try:
    ids = [build.get("id") for build in json.load(open(sys.argv[1])).get("data", [])]
except Exception:
    ids = []
sys.exit(0 if sys.argv[2] in ids else 1)
PY
}

api GET "/betaGroups/$GROUP_ID/builds?limit=200"
if has_build "$ANSWER" "$BUILD_ID"; then
  say "Build $BUILD_ID is already in the group"
else
  say "Adding build $BUILD_ID to the group"
  added=0
  for attempt in 1 2 3 4 5; do
    api POST "/betaGroups/$GROUP_ID/relationships/builds" \
      "{\"data\":[{\"type\":\"builds\",\"id\":\"$BUILD_ID\"}]}"
    api GET "/betaGroups/$GROUP_ID/builds?limit=200"
    if has_build "$ANSWER" "$BUILD_ID"; then
      added=1
      break
    fi
    # Apple answers that a build processed a moment ago does not exist, or that
    # it cannot take the group yet: the build is looked up again and the add is
    # retried, so a freshly processed upload is still offered to the testers.
    say "Apple did not take the build yet (attempt $attempt of 5): waiting 20s"
    sleep 20
    api GET "/builds?filter%5Bapp%5D=$APP_ID&filter%5Bversion%5D=$BUILD_NUMBER&limit=1"
    BUILD_ID=$(json_field "$ANSWER" data.0.id)
    [ -n "$BUILD_ID" ] || break
  done
  [ "$added" = 1 ] \
    || die "Build $BUILD_NUMBER could not be added to group $GROUP_ID. Apple said: $(head -c 800 "$ANSWER" 2>/dev/null)"
fi

say "TestFlight now offers build $BUILD_NUMBER to the internal testers: open TestFlight signed in with the same Apple ID and the app is listed, and Apple emails an invitation."

# The builds the group actually holds, which is what TestFlight shows.
say "Builds the group holds"
api GET "/betaGroups/$GROUP_ID/builds?limit=200"
python3 - "$ANSWER" <<'PY' || true
import json, sys
try:
    for build in json.load(open(sys.argv[1])).get("data", []):
        attributes = build.get("attributes", {})
        print(f"    build {attributes.get('version', '?')} — {attributes.get('processingState', '?')}")
except Exception:
    pass
PY
