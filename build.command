#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! /usr/bin/xcrun --find swiftc >/dev/null 2>&1; then
    echo '請先安裝 Xcode Command Line Tools，完成後再執行一次。'
    exit 1
fi
export MACOSX_DEPLOYMENT_TARGET=13.0
mkdir -p build
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/ShutterPad.app"
/usr/bin/xcrun swiftc -swift-version 5 Sources/PressCycle.swift Sources/FocusGrid.swift Tests/main.swift -o build/PressCycleTests
./build/PressCycleTests
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X Info.plist "$app/Contents/"
cp -X Sounds/{focus,shutter}.wav "$app/Contents/Resources/"
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -target "$arch-apple-macos13.0" -O Sources/*.swift -o "build/ShutterPad-$arch"
done
xcrun lipo -create build/ShutterPad-{arm64,x86_64} -output "$app/Contents/MacOS/ShutterPad"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify "$app"

if [[ ${1:-} == --package ]]; then
    ditto -c -k --keepParent --norsrc "$app" build/ShutterPad.zip
else
    ditto --norsrc "$app" build/ShutterPad.app
    open build/ShutterPad.app
fi
