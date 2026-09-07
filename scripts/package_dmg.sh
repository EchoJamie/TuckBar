#!/bin/bash
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"
if [[ "$#" -ne 0 ]]; then
    printf '用法：%s\n' "$0" >&2
    exit 2
fi

./scripts/build_app.sh --release
APP_DIR="$PROJECT_DIR/build/TuckBar.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist")"
DMG_PATH="$PROJECT_DIR/build/TuckBar-$VERSION.dmg"
STAGING_DIR="$(mktemp -d "$PROJECT_DIR/build/dmg-staging-XXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT

ditto "$APP_DIR" "$STAGING_DIR/TuckBar.app"
ln -s /Applications "$STAGING_DIR/Applications"
hdiutil create -ov -volname "TuckBar $VERSION" -srcfolder "$STAGING_DIR" -fs HFS+ -format UDZO "$DMG_PATH"
hdiutil verify "$DMG_PATH"
printf '安装包：%s\n' "$DMG_PATH"
