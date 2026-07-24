#!/bin/sh

set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BUILD_DIR="$PROJECT_DIR/build"
APP_DIR="$BUILD_DIR/Eureka Scale Lab.app"
EXECUTABLE="$PROJECT_DIR/.build/release/EurekaScaleLab"

swift build --package-path "$PROJECT_DIR" -c release

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$EXECUTABLE" "$APP_DIR/Contents/MacOS/EurekaScaleLab"
cp "$PROJECT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"

codesign \
    --force \
    --deep \
    --sign - \
    --entitlements "$PROJECT_DIR/Resources/EurekaScaleLab.entitlements" \
    "$APP_DIR"

echo "$APP_DIR"
