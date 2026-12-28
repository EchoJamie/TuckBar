#!/bin/bash
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"
# 产品版本唯一来源：Info.plist、包名与界面展示均读取此值。
VERSION='0.1.0'
PREVIEW_BUILD_NUMBER=1
RELEASE_BUILD_NUMBER=21
APP_NAME='TuckBar Preview'
BUILD_NUMBER=$PREVIEW_BUILD_NUMBER
if [[ "$#" -eq 1 && "$1" == '--release' ]]; then
    APP_NAME='TuckBar'
    BUILD_NUMBER=$RELEASE_BUILD_NUMBER
elif [[ "$#" -ne 0 ]]; then
    printf '用法：%s [--release]\n' "$0" >&2
    exit 2
fi
APP_DIR="$PROJECT_DIR/build/$APP_NAME.app"
ensure_not_running() {
    if [[ -f "$APP_DIR/Contents/MacOS/TuckBar" ]] && lsof -t "$APP_DIR/Contents/MacOS/TuckBar" >/dev/null 2>&1; then
        printf '请先正常退出 %s，再重新打包。\n' "$APP_DIR" >&2
        exit 1
    fi
}
ensure_not_running
SIGNING_NAME='Apple Development: echojamieee@outlook.com (9JHY98AJMC)'
SIGNING_IDENTITY="$(security find-identity -v -p codesigning | awk -v name="$SIGNING_NAME" 'index($0, "\"" name "\"") { print $2 }')"
if [[ ! "$SIGNING_IDENTITY" =~ ^[[:xdigit:]]{40}$ ]]; then
    printf '需要唯一有效的签名证书：%s；构建已停止，不回退到临时签名。\n' "$SIGNING_NAME" >&2
    exit 1
fi
swift build -c release -Xswiftc -warnings-as-errors
BIN_DIR="$(swift build -c release --show-bin-path)"
ensure_not_running
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/TuckBar" "$APP_DIR/Contents/MacOS/TuckBar"
cp "$PROJECT_DIR/Assets/Brand/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
mkdir -p "$APP_DIR/Contents/Resources/Brand"
cp "$PROJECT_DIR/Sources/TuckBar/Resources/Brand/AppLogo.png" "$APP_DIR/Contents/Resources/Brand/AppLogo.png"
cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TuckBar</string>
<key>CFBundleIdentifier</key><string>local.tuckbar.preview</string>
<key>CFBundleName</key><string>$APP_NAME</string>
<key>CFBundleDisplayName</key><string>TuckBar 收纳栏</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$APP_DIR/Contents/Info.plist"
codesign --force --sign "$SIGNING_IDENTITY" --identifier local.tuckbar.preview "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
codesign --display --requirements - "$APP_DIR"
printf '%s\n' "$APP_DIR"
