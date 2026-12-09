#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
cargo build --locked --release --lib
app=target/TheFlow.app/Contents
mkdir -p "$app/MacOS" target/swift-module-cache
swiftc -parse-as-library -O -module-cache-path target/swift-module-cache -I apple/include apple/TheFlowApp.swift apple/Sync.swift target/release/libtf_scratch.a -o "$app/MacOS/TheFlow"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TheFlow</string>
<key>CFBundleIdentifier</key><string>app.theflow.local</string>
<key>CFBundleName</key><string>TheFlow</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
</dict></plist>
PLIST
codesign --force --sign - target/TheFlow.app
