#!/bin/sh
# Builds build/smol-vid.app (and the smolvid command-line tool) in release mode.
# ARCHS="arm64 x86_64" builds universal binaries (default: this Mac's architecture only),
# VERSION=1.2.3 sets the app's version.
# ffmpeg is not bundled: the app and the tool use the one installed with `brew install ffmpeg`.
set -euo pipefail
cd "$(dirname "$0")/.."

# One release build per architecture, merged with lipo; stripped of debug and local symbols
# (which voids their ad-hoc signature, so they are signed again).
ARCHS="${ARCHS:-$(uname -m)}"
OUT=build/bin
rm -rf "$OUT"
mkdir -p "$OUT"
for product in SmolVidApp smolvid; do
    slices=""
    for arch in $ARCHS; do
        swift build -c release --arch "$arch" --product "$product"
        slice="$OUT/$product-$arch"
        # Swift 6.4 (Xcode 27) records the oldest supported macOS as the SDK, and macOS then draws the app in
        # its old style. Record the SDK it was really built with.
        built="$(swift build -c release --arch "$arch" --show-bin-path)/$product"
        minimum="$(vtool -show-build "$built" | awk '$1 == "minos" { print $2; exit }')"
        vtool -set-build-version macos "$minimum" "$(xcrun --sdk macosx --show-sdk-version)" \
            -replace -output "$slice" "$built"
        slices="$slices $slice"
    done
    lipo -create $slices -output "$OUT/$product"
    rm $slices
    strip -S -x "$OUT/$product"
    codesign --force --sign - "$OUT/$product"
done

APP=build/smol-vid.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$OUT/SmolVidApp" "$APP/Contents/MacOS/"
cp "$OUT/smolvid" "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/"
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# The purple accent color. Compiling it takes Xcode; without it, a few controls keep the system's color.
if xcrun --find actool >/dev/null 2>&1; then
    xcrun actool Resources/Assets.xcassets --compile "$APP/Contents/Resources" --platform macosx \
        --minimum-deployment-target 14.0 --accent-color AccentColor \
        --output-partial-info-plist "$OUT/assets.plist" >/dev/null
fi
codesign --force --sign - "$APP"

echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/SmolVidApp"))"
