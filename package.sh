#!/bin/bash
# Packs Cursomo.app into Cursomo.zip (used by Sparkle) and Cursomo.dmg (drag to Applications).
set -euo pipefail
cd "$(dirname "$0")"

APP="Cursomo.app"
rm -f Cursomo.zip Cursomo.dmg
ditto -c -k --sequesterRsrc --keepParent "$APP" Cursomo.zip

STAGE="$(mktemp -d)"
ditto "$APP" "$STAGE/$APP"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname Cursomo -srcfolder "$STAGE" -ov -format UDZO Cursomo.dmg >/dev/null
rm -rf "$STAGE"
