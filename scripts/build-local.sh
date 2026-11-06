#!/bin/bash
# Direct local build when SwiftPM ManifestAPI is broken. Never installs or launches.
set -euo pipefail
cd "$(dirname "$0")/.."
build="$PWD/.build/local-native"
deps="$PWD/.build/local-deps"
sdk="${NOWCAST_SDK_PATH:-$(xcrun --show-sdk-path)}"
mkdir -p "$build" "$deps"
archive="$deps/Sparkle.zip"
if [[ ! -f "$archive" ]]; then
  curl -fL --max-time 120 https://github.com/sparkle-project/Sparkle/releases/download/2.10.0/Sparkle-for-Swift-Package-Manager.zip -o "$archive"
fi
python3 - "$archive" <<'PY'
from pathlib import Path
import hashlib, sys
expected='17e28312b8e18ab7cdbbe09a6fb28cc55a5479ec6c371dbc07cdecd2a14fd959'
if hashlib.sha256(Path(sys.argv[1]).read_bytes()).hexdigest() != expected:
    sys.exit('Sparkle checksum mismatch; refusing to build')
PY
ditto -xk "$archive" "$deps/Sparkle"
framework="$deps/Sparkle/Sparkle.xcframework/macos-arm64_x86_64"
# Keep the core static so the app has no local-development dylib dependency.
swiftc -sdk "$sdk" -swift-version 5 -emit-library -static -emit-module -module-name NowcastCore Sources/NowcastCore/*.swift -emit-module-path "$build/NowcastCore.swiftmodule" -o "$build/libNowcastCore.a"
app="$build/Nowcast.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"
swiftc -sdk "$sdk" -swift-version 5 -parse-as-library -I "$build" "$build/libNowcastCore.a" -F "$framework" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks Sources/Nowcast/*.swift -o "$app/Contents/MacOS/Nowcast"
ditto "$framework/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp "$deps/Sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
cp Resources/Info.plist "$app/Contents/Info.plist"
version="$(bash scripts/version.sh --print)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $version" "$app/Contents/Info.plist"
bash scripts/make-icon.sh "$app/Contents/Resources/Nowcast.icns"
codesign --force --deep --sign - --timestamp=none --entitlements Resources/Nowcast.entitlements "$app"
codesign --verify --deep --strict "$app"
file "$app/Contents/MacOS/Nowcast"
printf '%s\n' "Built locally (not launched or installed): $app" 'Ad-hoc signed, not notarized. No DMG or release produced.'
