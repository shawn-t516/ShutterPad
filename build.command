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
/usr/bin/xcrun swiftc -swift-version 5 Sources/PressCycle.swift Sources/FocusGrid.swift Sources/TrackpadForce.swift Tests/main.swift -o build/PressCycleTests
./build/PressCycleTests
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp -X Info.plist "$app/Contents/"
cp -X Sounds/{focus,shutter}.wav "$app/Contents/Resources/"
sparkle=Sparkle-2.11.0.tar.xz
checksum=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
if [[ ! -f "build/$sparkle" ]]; then
    curl -q -fsSL --proto '=https' --proto-redir '=https' --max-time 180 \
        "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/$sparkle" -o "$stage/$sparkle"
    echo "$checksum  $stage/$sparkle" | shasum -a 256 -c -
    cp -X "$stage/$sparkle" build/
fi
echo "$checksum  build/$sparkle" | shasum -a 256 -c -
frameworks="$app/Contents/Frameworks"
tar -xJf "build/$sparkle" -C "$frameworks" --exclude XPCServices ./Sparkle.framework ./LICENSE
mv "$frameworks/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
xcrun swiftc -swift-version 5 -F "$frameworks" -Xlinker -rpath -Xlinker "$frameworks" \
    Sources/UpdateMenu.swift Tests/Updates/main.swift -o "$stage/UpdateTests"
"$stage/UpdateTests" "$app"
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -target "$arch-apple-macos13.0" -O -F "$frameworks" \
        -Xlinker -rpath -Xlinker @executable_path/../Frameworks Sources/*.swift -o "build/ShutterPad-$arch"
done
xcrun lipo -create build/ShutterPad-{arm64,x86_64} -output "$app/Contents/MacOS/ShutterPad"
framework="$frameworks/Sparkle.framework"
signing=(--sign -)
if [[ ${CODE_SIGN_IDENTITY:--} != - ]]; then
    signing=(--options runtime --sign "$CODE_SIGN_IDENTITY")
fi
for component in "$framework/Versions/B/Autoupdate" "$framework/Versions/B/Updater.app" "$framework" "$app"; do
    /usr/bin/codesign --force "${signing[@]}" "$component"
done
/usr/bin/codesign --verify --deep --strict --all-architectures "$app"

if [[ ${1:-} == --package ]]; then
    ditto -c -k --keepParent --norsrc "$app" build/ShutterPad.zip
else
    ditto --norsrc "$app" build/ShutterPad.app
    open build/ShutterPad.app
fi
