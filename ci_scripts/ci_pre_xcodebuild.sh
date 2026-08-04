#!/bin/sh
#
#  ci_pre_xcodebuild.sh
#  Runs immediately before each xcodebuild action (build / test / archive).
#
#  Its job is to catch the two things that fail *late* — during App Store
#  upload, long after the build looked green — and fail them early instead:
#  a missing app icon, and an icon that carries an alpha channel.
#
set -e

ICON_DIR="$CI_PRIMARY_REPOSITORY_PATH/myDeviceRecords/Assets.xcassets/AppIcon.appiconset"

echo "Verifying app icon…"

for icon in AppIcon.png AppIcon-Dark.png AppIcon-Tinted.png; do
    path="$ICON_DIR/$icon"

    if [ ! -f "$path" ]; then
        echo "✗ Missing $icon."
        echo "  Regenerate with: swift Tools/GenerateAppIcon.swift"
        exit 1
    fi

    width=$(sips -g pixelWidth "$path" | awk '/pixelWidth/ {print $2}')
    alpha=$(sips -g hasAlpha "$path" | awk '/hasAlpha/ {print $2}')

    if [ "$width" != "1024" ]; then
        echo "✗ $icon is ${width}px wide; App Store requires 1024."
        exit 1
    fi

    # App Store Connect rejects app icons containing an alpha channel, and it
    # only tells you at upload time — after a full archive has been built.
    if [ "$alpha" = "yes" ]; then
        echo "✗ $icon has an alpha channel; App Store Connect will reject it."
        exit 1
    fi

    echo "  ✓ $icon  ${width}px  no alpha"
done

echo "App icon OK."
