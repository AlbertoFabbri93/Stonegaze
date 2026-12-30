#!/bin/bash
# Builds Stonegaze using only the Xcode command line tools (no Xcode needed).
# Output: build/Stonegaze.app
#
# The name and bundle ID differ from BlinkMore, the app this is based on, so
# both can be installed at once without sharing settings or camera permission.
# The source folder keeps its original name to make upstream changes easy to
# merge.
#
# Usage: ./build.sh [version]   (the default version is the one in Info.plist)
set -euo pipefail

APP_NAME="Stonegaze"
BUNDLE_ID="io.github.albertofabbri93.stonegaze"
MIN_MACOS="14.0"
VERSION="${1:-}"

ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/BlinkMore"
ASSETS="$SRC/Assets.xcassets"
BUILD="$ROOT/build"
APP="$BUILD/$APP_NAME.app"
ICONSET="$BUILD/AppIcon.iconset"

rm -rf "$APP" "$ICONSET"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ICONSET"

echo "Compiling..."
SOURCES=()
while IFS= read -r -d '' file; do
    SOURCES+=("$file")
done < <(find "$SRC" -name '*.swift' -print0)

swiftc -O -j4 -swift-version 5 -parse-as-library \
    -target "$(uname -m)-apple-macos$MIN_MACOS" \
    -module-name BlinkMore \
    "${SOURCES[@]}" \
    -o "$APP/Contents/MacOS/$APP_NAME"

echo "Writing Info.plist..."
# Fill in the placeholders that Xcode would normally replace.
PLIST="$APP/Contents/Info.plist"
sed -e "s/\$(DEVELOPMENT_LANGUAGE)/en/" \
    -e "s/\$(EXECUTABLE_NAME)/$APP_NAME/" \
    -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$BUNDLE_ID/" \
    -e "s/\$(PRODUCT_NAME)/$APP_NAME/" \
    -e "s/\$(PRODUCT_BUNDLE_PACKAGE_TYPE)/APPL/" \
    -e "s/\$(MACOSX_DEPLOYMENT_TARGET)/$MIN_MACOS/" \
    "$SRC/Info.plist" > "$PLIST"
if grep -qF '$(' "$PLIST"; then
    echo "error: Info.plist has a placeholder that build.sh does not fill in" >&2
    exit 1
fi
plutil -insert CFBundleIconFile -string AppIcon "$PLIST"
if [ -n "$VERSION" ]; then
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$PLIST"
    plutil -replace CFBundleVersion -string "$VERSION" "$PLIST"
fi

echo "Adding icons..."
# The app icon has to be an .icns file, so render the SVG at each size it needs.
render_icon() {
    sips -s format png -z "$1" "$1" "$SRC/AppIcon.svg" --out "$ICONSET/$2" >/dev/null
}
for size in 16 32 128 256 512; do
    render_icon "$size" "icon_${size}x${size}.png"
    render_icon "$((size * 2))" "icon_${size}x${size}@2x.png"
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"
# Compiling the asset catalog needs Xcode, so add the menu bar icons as files.
for icon in OpenEyeIcon ClosedEyeIcon; do
    cp "$ASSETS/$icon.imageset/$icon.svg" "$APP/Contents/Resources/"
done

# The license requires its text to be included with every copy of the app.
cp "$ROOT/LICENSE.md" "$APP/Contents/Resources/LICENSE.md"

echo "Signing..."
# Ad hoc signature: runs on this Mac only, and macOS may ask for camera access
# again after a rebuild.
xattr -cr "$APP"
codesign --force --sign - --entitlements "$SRC/BlinkMore.entitlements" "$APP"
codesign --verify --strict "$APP"

echo "Built $APP"
