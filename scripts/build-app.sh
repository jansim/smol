#!/bin/sh
# Builds build/smol.app (and the smol command-line tool) in release mode.
# ARCHS="arm64 x86_64" builds universal binaries (default: this Mac's architecture only),
# VERSION=1.2.3 sets the app's version.
# ffmpeg, for videos and audio, is not bundled: the app and the tool use the one installed with `brew install ffmpeg`.
set -euo pipefail
cd "$(dirname "$0")/.."

# The bundled libraries, in case they weren't cloned along.
[ -e Vendor/CQPDF/qpdf/LICENSE.txt ] || git submodule update --init --depth 1

# One release build per architecture, merged with lipo; stripped of debug and local symbols
# (which voids their ad-hoc signature, so they are signed again).
ARCHS="${ARCHS:-$(uname -m)}"
OUT=build/bin
rm -rf "$OUT"
mkdir -p "$OUT"
for product in SmolApp smol; do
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

APP=build/smol.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$OUT/SmolApp" "$APP/Contents/MacOS/"
cp "$OUT/smol" "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/"
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# The icon (Resources/AppIcon.icon, made with Icon Composer) in its layered form for macOS 26, and the accent
# color. Compiling them takes Xcode 26; without it, the app has the flat icon.
if xcrun --find actool >/dev/null 2>&1; then
    xcrun actool Resources/Assets.xcassets Resources/AppIcon.icon --compile "$APP/Contents/Resources" \
        --platform macosx --minimum-deployment-target 14.0 --app-icon AppIcon --accent-color AccentColor \
        --output-partial-info-plist "$OUT/assets.plist" >/dev/null \
        || echo "warning: the icon could not be compiled; using the flat one" >&2
fi
# Licenses of the bundled libraries.
LICENSES="$APP/Contents/Resources/Licenses"
mkdir -p "$LICENSES"
cp LICENSE "$LICENSES/smol-LICENSE.txt"
cp Vendor/CQPDF/qpdf/LICENSE.txt "$LICENSES/qpdf-LICENSE.txt"
cp Vendor/CQPDF/qpdf/NOTICE.md "$LICENSES/qpdf-NOTICE.md"
cp Vendor/CJPEG/mozjpeg/LICENSE.md "$LICENSES/mozjpeg-LICENSE.md"
cp Vendor/CJPEG/mozjpeg/README.ijg "$LICENSES/mozjpeg-README.ijg"
cp Vendor/CPNG/lodepng/LICENSE "$LICENSES/lodepng-LICENSE.txt"
cp Vendor/CDeflate/libdeflate/COPYING "$LICENSES/libdeflate-COPYING.txt"
cp Vendor/CResize/stb_image_resize/LICENSE "$LICENSES/stb_image_resize-LICENSE.txt"
codesign --force --sign - "$APP"

echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/SmolApp"))"
