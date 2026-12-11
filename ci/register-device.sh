#!/usr/bin/env bash
# Registers an iPhone's UDID with this team, so an Ad Hoc profile can list it and
# the phone can install a build from a link. Registering a UDID that is already
# there is not an error: the run carries on with the device it finds.
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, set by the workflow, and an
# Admin role on that key. Takes the UDID as its argument.
set -euo pipefail

source "$(dirname "$0")/asc-api.sh"

UDID="${1:-${UDID:-}}"
UDID="$(printf '%s' "$UDID" | tr -d '[:space:]-' | tr '[:lower:]' '[:upper:]')"
[ -n "$UDID" ] || die "No UDID was given. Pass it as the first argument."

# A UDID is 40 hexadecimal characters on an iPhone and iPad, and 24 on newer
# iPhones; anything else is a typo that Apple would reject with a message about
# the format, so it is caught here with a clearer one.
case "$UDID" in
  *[!0-9A-F]*) die "The UDID has characters that are not hexadecimal: $UDID" ;;
esac
if [ "${#UDID}" -ne 40 ] && [ "${#UDID}" -ne 24 ]; then
  die "A UDID is 40 characters (or 24 on newer iPhones), and this one is ${#UDID}: $UDID"
fi

make_token
say "Checking whether $UDID is already registered"
api GET "/devices?filter%5Budid%5D=$UDID&limit=1"
if [ -n "$(json_field "$ANSWER" data.0.id)" ]; then
  say "$UDID is already registered, so nothing is made"
  exit 0
fi

make_token
say "Registering $UDID"
api POST /devices \
  "{\"data\":{\"type\":\"devices\",\"attributes\":{\"name\":\"iPhone $UDID\",\"platform\":\"IOS\",\"udid\":\"$UDID\"}}}"
[ -n "$(json_field "$ANSWER" data.id)" ] \
  || die "Apple did not register the device. It said: $(head -c 400 "$ANSWER" 2>/dev/null)"
say "Registered $UDID"
