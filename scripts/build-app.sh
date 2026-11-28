#!/bin/zsh
# Madori.app をビルドして署名する。出力: build/Madori.app
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=${1:-release}
./scripts/setup-signing.sh >/dev/null
swift build -c "$CONFIG" --product Madori
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Madori"
APP=build/Madori.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Madori"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
KC="$PWD/.signing/madori-dev.keychain-db"
security unlock-keychain -p madori-dev "$KC"
codesign --force --options runtime --keychain "$KC" --sign "Madori Local Signing" "$APP"
codesign -dr - "$APP" 2>&1 | grep designated
echo "built: $PWD/$APP"
