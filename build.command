#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! /usr/bin/xcrun --find swiftc >/dev/null 2>&1; then
    echo '請先安裝 Xcode Command Line Tools，完成後再執行一次。'
    exit 1
fi
export MACOSX_DEPLOYMENT_TARGET=13.0
mkdir -p build
app="build/ShutterPad.app"
/usr/bin/xcrun swiftc -swift-version 5 Sources/PressCycle.swift Tests/main.swift -o build/PressCycleTests
./build/PressCycleTests
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp Sounds/{focus,shutter}.wav "$app/Contents/Resources/"
/usr/bin/xcrun swiftc -swift-version 5 -O Sources/*.swift -framework AppKit -framework AVFoundation -o "$app/Contents/MacOS/ShutterPad"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify "$app"
echo "本機建置完成  $PWD/$app"
/usr/bin/open "$app"
