#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p .build
stage=$(mktemp -d "$PWD/.build/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="simple VA merge.app"
bundle="$stage/$app/Contents"
sdk=$(xcrun --sdk macosx --show-sdk-path)
mkdir -p "$bundle/MacOS" "$bundle/Resources"

for arch in x86_64 arm64; do
    target="$arch-apple-macos10.15"
    if [[ "$arch" == arm64 ]]; then target="arm64-apple-macos11.0"; fi
    xcrun clang -isysroot "$sdk" -target "$target" -fobjc-arc -O2 -Wall -Wextra \
        -Wno-deprecated-declarations -Werror=unguarded-availability-new \
        Sources/*.m -framework Cocoa -framework AVFoundation -framework CoreMedia \
        -framework AudioToolbox -o "$stage/SVAM-$arch"
done
xcrun lipo -create "$stage/SVAM-x86_64" "$stage/SVAM-arm64" -output "$bundle/MacOS/SVAM"
cp Resources/Info.plist "$bundle/"
cp -R Resources/*.lproj "$bundle/Resources/"
cp Resources/SVAM.icns "$bundle/Resources/"
codesign --force --sign - --timestamp=none "$stage/$app"
codesign --verify --strict "$stage/$app"
ditto "$stage/$app" "$app"
echo "$app"

if [[ "$1" == dmg ]]; then
    mkdir "$stage/disk"
    ditto "$stage/$app" "$stage/disk/$app"
    ln -s /Applications "$stage/disk/Applications"
    hdiutil create -quiet -fs HFS+ -format UDZO -volname "simple VA merge" \
        -srcfolder "$stage/disk" "$stage/SVAM.dmg"
    hdiutil verify -quiet "$stage/SVAM.dmg"
    mv -f "$stage/SVAM.dmg" SVAM.dmg
    echo "SVAM.dmg"
fi
