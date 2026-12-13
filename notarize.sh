#!/bin/bash
# Builds, signs, notarizes and staples Cursomo.app, so it opens on any Mac without warnings.
#
# Needs a "Developer ID Application" certificate in your keychain, plus notary credentials,
# either as a saved keychain profile:
#   xcrun notarytool store-credentials cursomo-notary --apple-id "<your Apple ID>" --team-id "<TEAMID>"
# or as environment variables: APPLE_ID, APPLE_TEAM_ID, APPLE_APP_PASSWORD (an app-specific password).
#
# Usage:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./notarize.sh
set -euo pipefail
cd "$(dirname "$0")"

: "${SIGN_IDENTITY:?Set SIGN_IDENTITY to your 'Developer ID Application: ... (TEAMID)' identity}"
NOTARY_PROFILE="${NOTARY_PROFILE:-cursomo-notary}"

./build.sh

APP="Cursomo.app"
SUBMIT="$(mktemp -d)/Cursomo-notarize.zip"
ditto -c -k --keepParent "$APP" "$SUBMIT"

if [[ -n "${APPLE_ID:-}" ]]; then
  xcrun notarytool submit "$SUBMIT" --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" \
    --password "$APPLE_APP_PASSWORD" --wait
else
  xcrun notarytool submit "$SUBMIT" --keychain-profile "$NOTARY_PROFILE" --wait
fi
rm -f "$SUBMIT"

# Attach the ticket so the app works offline, check Gatekeeper accepts it, then repack.
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"
./package.sh
echo "Notarized and stapled: $APP, Cursomo.zip and Cursomo.dmg are ready to share."
