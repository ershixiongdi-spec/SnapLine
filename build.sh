#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/晾图.app"
ARCH="${ARCH:-arm64}"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "编译中（${ARCH}）..."
swiftc \
  -O \
  -swift-version 5 \
  -target "$ARCH-apple-macosx13.0" \
  "$ROOT"/Sources/*.swift \
  -o "$APP/Contents/MacOS/SnapLine" \
  -framework AppKit \
  -framework Foundation \
  -framework Carbon \
  -framework ServiceManagement

cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

echo "签名中..."
codesign --force --sign - "$APP" >/dev/null 2>&1

echo "完成: $APP"
