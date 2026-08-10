#!/bin/sh
#
#  ci_pre_xcodebuild.sh
#  Runs immediately before each xcodebuild action (build / test / archive).
#
#  It does two jobs. First it stamps the version, so every push that reaches
#  TestFlight carries a number nobody had to remember to change. Then it
#  catches the two things that otherwise fail *late* — during App Store upload,
#  long after the build looked green — and fails them early instead: a missing
#  app icon, and an icon that carries an alpha channel.
#
set -e

REPO="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/.." && pwd)}"
ICON_DIR="$REPO/myDeviceRecords/Assets.xcassets/AppIcon.appiconset"
BUMP="$REPO/Tools/bump-version.sh"

# ── Version stamping ──────────────────────────────────────────
#
# CI_BUILD_NUMBER is Xcode Cloud's own counter. It goes up by one for every
# build the workflow runs, which — since a push is what starts a build — is
# exactly the "increment on every push" behaviour wanted, and it does it
# without a commit, a git hook, or write credentials on the runner.
#
# It is used for both numbers, and that is deliberate. The runner works from a
# throwaway clone: nothing written here is ever committed back, so *deriving*
# from CI_BUILD_NUMBER is the only way a number moves between builds.
# Incrementing whatever is in the file would produce the same value forever,
# because the file resets to the committed one every time.
#
# The build number takes it directly. The marketing version keeps the major and
# minor from source control — those stay a human decision, made with
# `Tools/bump-version.sh --bump-minor` and committed — and takes CI_BUILD_NUMBER
# as its patch. So 1.1 shipping as build 42 is version 1.1.42, and the next
# push is 1.1.43: always increasing, never colliding, and still saying which
# release line it belongs to.

if [ -n "$CI_BUILD_NUMBER" ] && [ -x "$BUMP" ]; then
    echo "Stamping version…"
    "$BUMP" --build "$CI_BUILD_NUMBER"

    # Only on archive. A test run has no reason to rewrite the marketing
    # version, and leaving it alone keeps the diff in the logs honest about
    # what a given action actually touched.
    if [ "$CI_XCODEBUILD_ACTION" = "archive" ]; then
        "$BUMP" --patch "$CI_BUILD_NUMBER"
    fi

    echo "  ✓ $("$BUMP" --print)"
else
    echo "No CI_BUILD_NUMBER — leaving the version at $("$BUMP" --print 2>/dev/null || echo 'whatever is committed')."
fi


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
