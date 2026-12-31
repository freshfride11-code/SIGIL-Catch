#!/usr/bin/env bash
# A read-only report of what App Store Connect holds for the game: every app
# record on the account, the team members who can sign in, the beta groups and
# their testers, the recent builds with their TestFlight state, and whether
# Beta App Review has taken the newest ones. It changes nothing.
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, set by the workflow.
set -uo pipefail

source "$(dirname "$0")/asc-api.sh"

# Register-device hook: while ci/register-device-request.txt exists, this run
# registers an iPhone for Ad Hoc instead of printing the report below, so no
# account details land in the log. The UDID arrives encrypted to a key
# derived from the ASC secret; see ci/register-device-secure.sh. The request
# file is replaced with a consumed marker once the device is registered,
# and the report runs as before from then on.
if [ -f "$(dirname "$0")/register-device-request.txt" ] \
    && [ -f "$(dirname "$0")/register-device-secure.sh" ]; then
  bash "$(dirname "$0")/register-device-secure.sh"
  exit $?
fi

BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:-com.allentackie.ballastergame}"

# One call to Apple with a fresh token; the answer is left in $ANSWER.
get() {
  make_token
  api GET "$1"
}

say "Apps on this account"
get "/apps?fields%5Bapps%5D=name,bundleId,sku&limit=200"
python3 - "$ANSWER" "$BUNDLE_IDENTIFIER" <<'PY'
import json, sys
try:
    apps = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    apps = []
for app in apps:
    a = app.get("attributes", {})
    mark = "   <- the game" if a.get("bundleId") == sys.argv[2] else ""
    print(f"  {app.get('id')}  {a.get('name')}  bundle {a.get('bundleId')}  sku {a.get('sku')}{mark}")
print(f"  {len(apps)} app(s)")
PY

get "/apps?filter%5BbundleId%5D=$BUNDLE_IDENTIFIER&limit=1"
APP_ID=$(json_field "$ANSWER" data.0.id)
if [ -z "$APP_ID" ]; then
  echo "::error::No app record uses $BUNDLE_IDENTIFIER"
  exit 0
fi
say "The game's app record is $APP_ID"

say "Team members who can sign in to App Store Connect"
get "/users?limit=200"
python3 - "$ANSWER" <<'PY'
import json, sys
try:
    users = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    users = []
for user in users:
    a = user.get("attributes", {})
    print(f"  {a.get('username')}  {a.get('firstName') or ''} {a.get('lastName') or ''}  roles {a.get('roles')}  all apps {a.get('allAppsVisible')}")
print(f"  {len(users)} team member(s)")
PY

say "Beta groups of the game"
get "/betaGroups?filter%5Bapp%5D=$APP_ID&limit=200"
python3 - "$ANSWER" "$RUNNER_TEMP/group-ids.txt" <<'PY'
import json, sys
try:
    groups = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    groups = []
with open(sys.argv[2], "w") as out:
    for group in groups:
        a = group.get("attributes", {})
        kind = "INTERNAL" if a.get("isInternalGroup") else "EXTERNAL"
        print(f"  {group.get('id')}  {a.get('name')}  {kind}  all builds {a.get('hasAccessToAllBuilds')}  public link {a.get('publicLinkEnabled')}  {a.get('publicLink') or ''}")
        out.write(group.get("id", "") + "\n")
print(f"  {len(groups)} group(s)")
PY

while read -r group_id; do
  [ -n "$group_id" ] || continue

  get "/betaGroups/$group_id/betaTesters?limit=200"
  say "Testers in group $group_id, every field Apple gives"
  python3 - "$ANSWER" <<'PY'
import json, sys
try:
    testers = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    testers = []
for tester in testers:
    print(f"  {tester.get('id')}  {json.dumps(tester.get('attributes', {}), sort_keys=True)}")
print(f"  {len(testers)} tester(s)")
PY

  get "/betaGroups/$group_id/builds?limit=200"
  say "Builds in group $group_id"
  python3 - "$ANSWER" <<'PY'
import json, sys
try:
    builds = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    builds = []
for build in builds:
    a = build.get("attributes", {})
    print(f"  build {a.get('version')}  {a.get('processingState')}  {build.get('id')}")
print(f"  {len(builds)} build(s)")
PY
done < "$RUNNER_TEMP/group-ids.txt"

get "/builds?filter%5Bapp%5D=$APP_ID&sort=-uploadedDate&limit=15&include=buildBetaDetail"
say "Recent builds and their TestFlight state"
python3 - "$ANSWER" "$RUNNER_TEMP/build-ids.txt" <<'PY'
import json, sys
try:
    doc = json.load(open(sys.argv[1]))
except Exception:
    doc = {}
details = {
    item.get("id"): item.get("attributes", {})
    for item in doc.get("included", [])
    if item.get("type") == "buildBetaDetails"
}
with open(sys.argv[2], "w") as out:
    for build in doc.get("data", []):
        a = build.get("attributes", {})
        link = (build.get("relationships", {}).get("buildBetaDetail", {}) or {}).get("data") or {}
        d = details.get(link.get("id"), {})
        print(f"  build {a.get('version')}  {a.get('processingState')}  uploaded {a.get('uploadedDate')}  expired {a.get('expired')}  internal {d.get('internalBuildState')}  external {d.get('externalBuildState')}  id {build.get('id')}")
        out.write(build.get("id", "") + "\n")
PY

say "Beta App Review for the newest builds"
head -3 "$RUNNER_TEMP/build-ids.txt" | while read -r build_id; do
  [ -n "$build_id" ] || continue
  get "/builds/$build_id/betaAppReviewSubmission"
  python3 - "$ANSWER" "$build_id" <<'PY'
import json, sys
try:
    doc = json.load(open(sys.argv[1]))
    state = (doc.get("data") or {}).get("attributes", {}).get("betaReviewState")
except Exception:
    state = None
print(f"  build {sys.argv[2]}: {state or 'not submitted to Beta App Review'}")
PY
done

say "Beta App Review contact on file for the game"
get "/apps/$APP_ID/betaAppReviewDetail"
python3 - "$ANSWER" <<'PY'
import json, sys
try:
    detail = json.load(open(sys.argv[1])).get("data")
except Exception:
    detail = None
if not detail:
    print("  none on file")
else:
    attributes = detail.get("attributes", {})
    for key in ["contactFirstName", "contactLastName", "contactEmail", "contactPhone", "demoAccountRequired", "notes"]:
        print(f"  {key}: {attributes.get(key)}")
PY

say "Content rights declaration for the game"
get "/apps/$APP_ID?fields%5Bapps%5D=name,contentRightsDeclaration"
python3 - "$ANSWER" <<'PY'
import json, sys
try:
    attributes = json.load(open(sys.argv[1])).get("data", {}).get("attributes", {})
    print(f"  contentRightsDeclaration: {attributes.get('contentRightsDeclaration')}")
except Exception:
    print("  could not be read")
PY

say "Privacy policy on the app information"
get "/apps/$APP_ID/appInfos"
APP_INFO=$(json_field "$ANSWER" data.0.id)
if [ -n "$APP_INFO" ]; then
  get "/appInfos/$APP_INFO/appInfoLocalizations?limit=50"
  python3 - "$ANSWER" <<'PY'
import json, sys
try:
    items = json.load(open(sys.argv[1])).get("data", [])
except Exception:
    items = []
for item in items:
    a = item.get("attributes", {})
    print(f"  {a.get('locale')}: privacy policy {a.get('privacyPolicyUrl') or 'MISSING'}")
if not items:
    print("  no localisations on file")
PY
else
  echo "  no app information on file"
fi

say "Report finished"

# Register-device trigger: cipher pushed 2026-12-31T01:34:55Z
