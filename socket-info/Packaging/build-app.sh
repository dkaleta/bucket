#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build -c release
products=$(swift build -c release --show-bin-path)
app=".build/Eve Energy Diagnostics.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Packaging/Info.plist "$app/Contents/"
cp Packaging/AppIcon.icns "$app/Contents/Resources/"
cp "$products/SocketInfo" "$app/Contents/MacOS/"
ditto "$products/SocketInfo_SocketInfo.bundle" "$app/Contents/Resources/SocketInfo_SocketInfo.bundle"
identity=${SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2; exit}')}
codesign --force --sign "${identity:--}" "$app"
codesign --verify --strict "$app"
