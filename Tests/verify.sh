#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/.build/verification"
ui="$work/WindowCheck.app/Contents"
mkdir -p "$ui/MacOS" "$ui/Resources"
cp -R Resources/*.lproj "$ui/Resources/"
cp Resources/Info.plist "$ui/Info.plist"
plutil -replace CFBundleIdentifier -string io.github.rromuss.svam.window-check "$ui/Info.plist"
flags=(-fobjc-arc -Wno-deprecated-declarations -O1)
media=(Sources/SVLanguage.m Sources/SVQueue.m Sources/SVMerge.m)
frameworks=(-framework Cocoa -framework AVFoundation -framework AudioToolbox -framework CoreMedia)
for cpu in x86_64 arm64; do
    minimum=10.15
    if [[ "$cpu" == arm64 ]]; then minimum=11.0; fi
    xcrun clang -target "$cpu-apple-macos$minimum" "${flags[@]}" "${media[@]}" \
        Tests/MediaCheck.m "${frameworks[@]}" -o "$work/check-$cpu"
done
xcrun clang "${flags[@]}" "${media[@]}" Sources/SVWindow.m Tests/WindowCheck.m \
    "${frameworks[@]}" -o "$ui/MacOS/SVAM"
python3 Tests/verify.py "$work"
xcrun clang "${flags[@]}" Tests/LaunchCheck.m -framework Cocoa -o "$work/launch-check"
"$work/launch-check" "$PWD/simple VA merge.app" "$(uname -m)"
if [[ "$(uname -m)" == arm64 ]]; then
    "$work/launch-check" "$PWD/simple VA merge.app" x86_64
fi
