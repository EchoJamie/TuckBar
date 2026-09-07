#!/bin/bash
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"
BRAND_DIR="$PROJECT_DIR/Assets/Brand"
MASTER="$BRAND_DIR/Master.png"
ICONSET="$BRAND_DIR/AppIcon.iconset"
test -s "$MASTER"
mkdir -p "$ICONSET" Sources/TuckBar/Resources/Brand build/brand-tools
sips -z 1024 1024 "$MASTER" --out Sources/TuckBar/Resources/Brand/AppLogo.png >/dev/null
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$MASTER" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    retina_size=$((size * 2))
    sips -z "$retina_size" "$retina_size" "$MASTER" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$BRAND_DIR/AppIcon.icns"
swiftc -warnings-as-errors Sources/TuckBar/Brand/BrandDrawing.swift scripts/export_brand.swift -o build/brand-tools/export-brand
build/brand-tools/export-brand "$MASTER" "$BRAND_DIR"
