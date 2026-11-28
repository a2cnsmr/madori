#!/bin/zsh
# Madori Spike をビルドして .app にまとめ、ad-hoc 署名する。
# 注意: ad-hoc 署名は再ビルドのたびに署名が変わり、アクセシビリティ許可が外れる。
set -euo pipefail
cd "$(dirname "$0")"
APP=build/MadoriSpike.app
mkdir -p "$APP/Contents/MacOS"
swiftc -O Sources/main.swift -o "$APP/Contents/MacOS/MadoriSpike"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>dev.madori.spike</string>
  <key>CFBundleName</key><string>MadoriSpike</string>
  <key>CFBundleExecutable</key><string>MadoriSpike</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
</dict>
</plist>
EOF
codesign --force --sign - "$APP"
echo "built: $PWD/$APP"
