#!/usr/bin/env bash
# Opens a public TestFlight link for the build this run uploaded, so the app
# installs by tapping one URL on the phone: no invitation, no email, and no
# tester to add. Anyone with the link can install, up to `publicLinkLimit`.
#
# The first build on a public link goes to Beta App Review, which Apple takes
# a few hours to a day to answer; every build after it is usually reviewed
# within minutes. The link only installs once the review says APPROVED.
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, set by the workflow.
set -euo pipefail

source "$(dirname "$0")/asc-api.sh"

BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:-com.allentackie.ballastergame}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
GROUP_NAME="${GROUP_NAME:-Public}"

make_token
say "Looking up the app record for $BUNDLE_IDENTIFIER"
api GET "/apps?filter%5BbundleId%5D=$BUNDLE_IDENTIFIER&limit=1"
APP_ID=$(json_field "$ANSWER" data.0.id)
[ -n "$APP_ID" ] || die "No app record uses $BUNDLE_IDENTIFIER."

say "Looking up build $BUILD_NUMBER"
api GET "/builds?filter%5Bapp%5D=$APP_ID&filter%5Bversion%5D=$BUILD_NUMBER&limit=1"
BUILD_ID=$(json_field "$ANSWER" data.0.id)
[ -n "$BUILD_ID" ] || die "Build $BUILD_NUMBER is not in App Store Connect yet."

# The group that carries the link. A public link only exists on an external
# group, so one is made once and reused by every build after it.
say "Looking up the $GROUP_NAME group"
api GET "/betaGroups?filter%5Bapp%5D=$APP_ID&filter%5BisInternalGroup%5D=false&limit=200"
GROUP_ID=$(python3 - "$ANSWER" "$GROUP_NAME" <<'PY'
import json, sys
try:
    groups = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    groups = []
for group in groups:
    if group.get("attributes", {}).get("name") == sys.argv[2]:
        print(group["id"])
        break
PY
)
if [ -z "$GROUP_ID" ]; then
  say "Making the $GROUP_NAME group with a public link"
  api POST /betaGroups \
    "{\"data\":{\"type\":\"betaGroups\",\"attributes\":{\"name\":\"$GROUP_NAME\",\"publicLinkEnabled\":true,\"publicLinkLimit\":100,\"hasAccessToAllBuilds\":true},\"relationships\":{\"app\":{\"data\":{\"type\":\"apps\",\"id\":\"$APP_ID\"}}}}}"
  GROUP_ID=$(json_field "$ANSWER" data.id)
  [ -n "$GROUP_ID" ] \
    || die "No external group could be made. Apple said: $(head -c 800 "$ANSWER" 2>/dev/null)"
fi
say "External group $GROUP_ID"

# A public link needs the build approved, so it is put in front of review
# before the group takes it. A build already in review is left alone.
# Beta App Review will not take a build without a Beta App Description and a
# feedback address for the app. They are set on its en-US localisation, which is
# made once and updated on every run after that.
BETA_DESCRIPTION="Ballaster is a one-thumb arcade game. Catch falling tiles with a glowing orb across four lanes. It has no account, no sign-in and no purchases. Play a run, try to beat your best score, and compare runs with a friend on a FaceTime call."
BETA_EMAIL="inquiry@ballaster.app"
say "Setting the Beta App Description"
api GET "/apps/$APP_ID/betaAppLocalizations?limit=50"
LOCALIZATION_ID=$(python3 - "$ANSWER" <<'PY'
import json, sys
try:
    items = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    items = []
for item in items:
    if item.get("attributes", {}).get("locale") == "en-US":
        print(item["id"])
        break
PY
)
if [ -n "$LOCALIZATION_ID" ]; then
  api PATCH "/betaAppLocalizations/$LOCALIZATION_ID" \
    "{\"data\":{\"type\":\"betaAppLocalizations\",\"id\":\"$LOCALIZATION_ID\",\"attributes\":{\"description\":\"$BETA_DESCRIPTION\",\"feedbackEmail\":\"$BETA_EMAIL\"}}}"
else
  api POST /betaAppLocalizations \
    "{\"data\":{\"type\":\"betaAppLocalizations\",\"attributes\":{\"locale\":\"en-US\",\"description\":\"$BETA_DESCRIPTION\",\"feedbackEmail\":\"$BETA_EMAIL\"},\"relationships\":{\"app\":{\"data\":{\"type\":\"apps\",\"id\":\"$APP_ID\"}}}}}"
fi

say "Putting build $BUILD_ID in front of Beta App Review"
api POST /betaAppReviewSubmissions \
  "{\"data\":{\"type\":\"betaAppReviewSubmissions\",\"relationships\":{\"build\":{\"data\":{\"type\":\"builds\",\"id\":\"$BUILD_ID\"}}}}}"

say "Adding build $BUILD_ID to the group"
api POST "/betaGroups/$GROUP_ID/relationships/builds" \
  "{\"data\":[{\"type\":\"builds\",\"id\":\"$BUILD_ID\"}]}"

api GET "/betaGroups/$GROUP_ID?fields%5BbetaGroups%5D=publicLink,publicLinkEnabled"
LINK=$(json_field "$ANSWER" data.attributes.publicLink)
api GET "/builds/$BUILD_ID/betaAppReviewSubmission?fields%5BbetaAppReviewSubmissions%5D=betaReviewState"
REVIEW=$(json_field "$ANSWER" data.attributes.betaReviewState)

say "Beta App Review: ${REVIEW:-not submitted}"
if [ -n "$LINK" ]; then
  say "Public link: $LINK"
else
  say "The public link is not available until the build is approved."
fi
