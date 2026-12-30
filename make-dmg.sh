#!/bin/bash
# Builds Stonegaze and packs it into a disk image for installing.
# Output: build/Stonegaze-<version>.dmg
#
# Usage: ./make-dmg.sh <version>   (for example ./make-dmg.sh 1.1)
set -euo pipefail

VERSION="${1:-}"
if ! [[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
    echo "Usage: ./make-dmg.sh <version>, such as 1.1 or 1.1.2" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")" && pwd)"
STAGE="$ROOT/build/dmg"
DMG="$ROOT/build/Stonegaze-$VERSION.dmg"

"$ROOT/build.sh" "$VERSION"

echo "Creating the disk image..."
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
ditto "$ROOT/build/Stonegaze.app" "$STAGE/Stonegaze.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Stonegaze $VERSION" -srcfolder "$STAGE" \
    -fs HFS+ -format UDZO "$DMG"
rm -rf "$STAGE"
hdiutil verify -quiet "$DMG"

echo "Created $DMG"
