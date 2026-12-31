#!/bin/bash

# Exit on error
set -e

# Default parameters
APP_PATH="./build/RipDeluxe.app"
DMG_PATH="../dist/RipDeluxe.dmg" # Will be modified with version and build
README_PATH=""
BACKGROUND_IMAGE="./dmg_assets/dmg-background.png"
VOLUME_ICON="./dmg_assets/dmg-icon.icns"
VOLUME_NAME="App Installer"
WINDOW_POS_X=200
WINDOW_POS_Y=120
WINDOW_WIDTH=1200
WINDOW_HEIGHT=600
ICON_SIZE=100
APP_POS_X=200
APP_POS_Y=190
README_POS_X=400
README_POS_Y=190
APP_LINK_POS_X=600
APP_LINK_POS_Y=185
MIN_SPACE_MB=1024

usage() {
    echo "Usage: $0 --readme <readme_path> [--app <app_path>] [--dmg <dmg_path>] [--background <background_path>] [--volicon <volicon_path>]"
    exit 1
}

while [[ "$#" -gt 0 ]]; do
    case $1 in
        --app) APP_PATH="$2"; shift ;;
        --dmg) DMG_PATH="$2"; shift ;;
        --readme) README_PATH="$2"; shift ;;
        --background) BACKGROUND_IMAGE="$2"; shift ;;
        --volicon) VOLUME_ICON="$2"; shift ;;
        *) usage ;;
    esac
    shift
done

if [ -z "$README_PATH" ]; then
    echo "Error: --readme parameter is required"
    usage
fi

APP_NAME=$(basename "$APP_PATH")
VOLUME_NAME="${APP_NAME%.app} Installer"

INFO_PLIST="$APP_PATH/Contents/Info.plist"
if [ ! -f "$INFO_PLIST" ]; then
    echo "Error: Info.plist not found at $INFO_PLIST"
    exit 1
fi

APP_VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$INFO_PLIST" 2>/dev/null)
BUILD_NUMBER=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$INFO_PLIST" 2>/dev/null)
if [ -z "$APP_VERSION" ] || [ -z "$BUILD_NUMBER" ]; then
    echo "Error: Could not retrieve version/build from $INFO_PLIST"
    exit 1
fi

DMG_DIR=$(dirname "$DMG_PATH")
DMG_BASE=$(basename "$DMG_PATH" .dmg)
DMG_PATH="$DMG_DIR/${DMG_BASE}-${APP_VERSION}_${BUILD_NUMBER}.dmg"

for f in "$APP_PATH" "$README_PATH" "$BACKGROUND_IMAGE" "$VOLUME_ICON"; do
    if [ ! -e "$f" ]; then
        echo "Error: Not found: $f"
        exit 1
    fi
done

if [ -f "$DMG_PATH" ]; then
    rm -f "$DMG_PATH"
fi

AVAILABLE_SPACE=$(df -Pk "$DMG_DIR" | awk 'END { print int($4 / 1024) }')
if [ "$AVAILABLE_SPACE" -lt "$MIN_SPACE_MB" ]; then
    echo "Error: Insufficient disk space. Need $MIN_SPACE_MB MB, got ${AVAILABLE_SPACE} MB."
    exit 1
fi

if ! command -v create-dmg &> /dev/null; then
    echo "Error: create-dmg not found. Install via 'brew install create-dmg'."
    exit 1
fi

echo "Self-signing the app..."
codesign --sign - --force --deep "$APP_PATH" || {
    echo "Warning: Code signing failed. Continuing without signature."
}

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

cp -R "$APP_PATH" "$TEMP_DIR/"
README_FILENAME=$(basename "$README_PATH")
cp "$README_PATH" "$TEMP_DIR/$README_FILENAME"

create-dmg \
    --volname "$VOLUME_NAME" \
    --volicon "$VOLUME_ICON" \
    --background "$BACKGROUND_IMAGE" \
    --window-pos "$WINDOW_POS_X" "$WINDOW_POS_Y" \
    --window-size "$WINDOW_WIDTH" "$WINDOW_HEIGHT" \
    --icon-size "$ICON_SIZE" \
    --icon "$APP_NAME" "$APP_POS_X" "$APP_POS_Y" \
    --icon "$README_FILENAME" "$README_POS_X" "$README_POS_Y" \
    --hide-extension "$APP_NAME" \
    --app-drop-link "$APP_LINK_POS_X" "$APP_LINK_POS_Y" \
    --no-internet-enable \
    --skip-jenkins \
    "$DMG_PATH" \
    "$TEMP_DIR"

echo "gendmg.sh: DMG created at: $DMG_PATH"
ls -lh "$DMG_PATH"
