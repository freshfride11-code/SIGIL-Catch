#!/usr/bin/env bash
# Fills the App Store page for the app record through the App Store Connect API:
# its name, its category, its age rating, the privacy policy link and the
# support link. Everything a submission needs except the screenshots and the
# final "Submit" tap, which the App Store Connect site itself does.
#
# The app record has to exist already: Apple's API can make every other change
# but not create an app. Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, set
# by the workflow, and the paths of the two pages the workflow uploaded.
set -euo pipefail

source "$(dirname "$0")/asc-api.sh"

BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:-com.allentackie.ballastergame}"
APP_NAME="${APP_NAME:-Ballaster}"
APP_SUBTITLE="${APP_SUBTITLE:-Catch the falling tiles}"
APP_DESCRIPTION="${APP_DESCRIPTION:-Catch the falling tiles with the orb you steer. Every tile is a Perfect, a combo or a shield, and every look changes the field under it. Chase your best score, keep your streak alive, and let the soundtrack follow how you play.}"
APP_KEYWORDS="${APP_KEYWORDS:-arcade,catcher,music,rhythm,orb,tiles,highscore,game center}"
PRIVACY_URL="${PRIVACY_URL:?PRIVACY_URL is needed: the public address of the privacy policy the workflow uploaded}"
SUPPORT_URL="${SUPPORT_URL:-$PRIVACY_URL}"

make_token
say "Looking up the app record for $BUNDLE_IDENTIFIER"
api GET "/apps?filter%5BbundleId%5D=$BUNDLE_IDENTIFIER&limit=1"
APP_ID=$(json_field "$ANSWER" data.0.id)
[ -n "$APP_ID" ] || die "No app record uses $BUNDLE_IDENTIFIER. Create it on the App Store Connect website (Apps > +), then run this again."
say "App record $APP_ID"

api GET "/apps/$APP_ID/appInfos?limit=1"
INFO_ID=$(json_field "$ANSWER" data.0.id)
[ -n "$INFO_ID" ] || die "The app has no app info. Apple said: $(head -c 800 "$ANSWER" 2>/dev/null)"
say "App info $INFO_ID"

# The name, the subtitle and the privacy policy link are the info's
# localization for the app's primary language.
say "Looking up the app info localization"
api GET "/appInfos/$INFO_ID/appInfoLocalizations?limit=200"
LOCALIZATION_ID=$(python3 - "$ANSWER" "${PRIMARY_LOCALE:-en-US}" <<'PY'
import json, sys
try:
    rows = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    rows = []
for row in rows:
    if row.get("attributes", {}).get("locale") == sys.argv[2]:
        print(row["id"])
        break
PY
)
if [ -n "$LOCALIZATION_ID" ]; then
  say "Setting the name, subtitle and privacy policy link"
  api PATCH "/appInfoLocalizations/$LOCALIZATION_ID" \
    "{\"data\":{\"type\":\"appInfoLocalizations\",\"id\":\"$LOCALIZATION_ID\",\"attributes\":{\"name\":\"$APP_NAME\",\"subtitle\":\"$APP_SUBTITLE\",\"privacyPolicyUrl\":\"$PRIVACY_URL\"}}}"
else
  say "Making the ${PRIMARY_LOCALE:-en-US} app info localization"
  api POST /appInfoLocalizations \
    "{\"data\":{\"type\":\"appInfoLocalizations\",\"attributes\":{\"locale\":\"${PRIMARY_LOCALE:-en-US}\",\"name\":\"$APP_NAME\",\"subtitle\":\"$APP_SUBTITLE\",\"privacyPolicyUrl\":\"$PRIVACY_URL\"},\"relationships\":{\"appInfo\":{\"data\":{\"type\":\"appInfos\",\"id\":\"$INFO_ID\"}}}}}"
fi

# Games, with action as the subcategory: the category is what the store
# sorts the app by, and the game is an arcade catcher.
say "Setting the category to Games"
api PATCH "/appInfos/$INFO_ID" \
  "{\"data\":{\"type\":\"appInfos\",\"id\":\"$INFO_ID\",\"relationships\":{\"primaryCategory\":{\"data\":{\"type\":\"appCategories\",\"id\":\"GAMES\"}},\"primarySubcategoryOne\":{\"data\":{\"type\":\"appCategories\",\"id\":\"GAMES_ACTION\"}}}}}"

# 13+, because some of the soundtrack is written for listeners of 13 and over.
# The override pins the rating the terms and the privacy policy promise.
say "Setting the age rating to 13+"
api GET "/appInfos/$INFO_ID/ageRatingDeclaration"
RATING_ID=$(json_field "$ANSWER" data.id)
if [ -n "$RATING_ID" ]; then
  api PATCH "/ageRatingDeclarations/$RATING_ID" \
    "{\"data\":{\"type\":\"ageRatingDeclarations\",\"id\":\"$RATING_ID\",\"attributes\":{\"ageRatingOverrideV2\":\"THIRTEEN_PLUS\",\"matureOrSuggestiveThemes\":\"INFREQUENT\",\"profanityOrCrudeHumor\":\"NONE\",\"violenceCartoonOrFantasy\":\"NONE\"}}}"
else
  echo "::warning::This app has no age rating declaration yet: set the age rating to 13+ under App Store Connect > the app > App Information > Age Rating."
fi

# The support link and the store text live on the version's localization,
# not on the app info: a submission cannot be made without them.
say "Looking up the store version"
api GET "/apps/$APP_ID/appStoreVersions?limit=200"
VERSION_ID=$(python3 - "$ANSWER" <<'PY'
import json, sys
try:
    rows = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    rows = []
for row in rows:
    state = row.get("attributes", {}).get("appStoreState")
    if state in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED"):
        print(row["id"])
        break
PY
)
if [ -z "$VERSION_ID" ]; then
  say "No version is waiting to be submitted. Open the app on the App Store Connect website, add a version, then run this again."
else
  say "Store version $VERSION_ID"
  api GET "/appStoreVersions/$VERSION_ID/appStoreVersionLocalizations?limit=200"
  VERSION_LOCALIZATION_ID=$(python3 - "$ANSWER" "${PRIMARY_LOCALE:-en-US}" <<'PY'
import json, sys
try:
    rows = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    rows = []
for row in rows:
    if row.get("attributes", {}).get("locale") == sys.argv[2]:
        print(row["id"])
        break
PY
)
  if [ -n "$VERSION_LOCALIZATION_ID" ]; then
    say "Setting the store text, the support link and the privacy policy link"
    api PATCH "/appStoreVersionLocalizations/$VERSION_LOCALIZATION_ID" \
      "{\"data\":{\"type\":\"appStoreVersionLocalizations\",\"id\":\"$VERSION_LOCALIZATION_ID\",\"attributes\":{\"description\":\"$APP_DESCRIPTION\",\"keywords\":\"$APP_KEYWORDS\",\"supportUrl\":\"$SUPPORT_URL\"}}}"
  else
    say "Making the ${PRIMARY_LOCALE:-en-US} store localization"
    api POST /appStoreVersionLocalizations \
      "{\"data\":{\"type\":\"appStoreVersionLocalizations\",\"attributes\":{\"locale\":\"${PRIMARY_LOCALE:-en-US}\",\"description\":\"$APP_DESCRIPTION\",\"keywords\":\"$APP_KEYWORDS\",\"supportUrl\":\"$SUPPORT_URL\"},\"relationships\":{\"appStoreVersion\":{\"data\":{\"type\":\"appStoreVersions\",\"id\":\"$VERSION_ID\"}}}}}"
  fi
fi

say "The page is filled in: name, category, age rating, privacy policy and support link."
say "What is left is the screenshots and the Submit for Review button on the App Store Connect website."
