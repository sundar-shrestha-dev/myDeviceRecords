#!/bin/sh
#
#  bump-version.sh
#  The one place that knows how to move this project's version numbers.
#
#  Two numbers, two different jobs:
#
#    CURRENT_PROJECT_VERSION  the build number. Must be unique for every
#                             binary uploaded under one marketing version,
#                             and App Store Connect rejects a repeat — this
#                             is the one that genuinely has to move on every
#                             push.
#    MARKETING_VERSION        the version people see. 1.1, 2.0.
#
#  Both live in project.pbxproj rather than an Info.plist, because the target
#  generates its Info.plist (GENERATE_INFOPLIST_FILE = YES). That is also why
#  agvtool isn't used here: without VERSIONING_SYSTEM = apple-generic it has
#  nothing to write to, and setting that up would mean a second source of
#  truth for the same two numbers.
#
#  Usage:
#    bump-version.sh --print                 show the current pair
#    bump-version.sh --build <n>             set the build number
#    bump-version.sh --bump-build            build number + 1
#    bump-version.sh --patch <n>             set the marketing patch component
#    bump-version.sh --bump-patch            1.1   -> 1.1.1  -> 1.1.2
#    bump-version.sh --bump-minor            1.1.7 -> 1.2
#    bump-version.sh --bump-major            1.2   -> 2.0
#
#  Every write is applied to *all* build configurations, so Debug and Release
#  cannot drift apart — a debug build that reports a different version than
#  the release one is a bug report nobody can reproduce.
#
set -e

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PBXPROJ="$ROOT/myDeviceRecords.xcodeproj/project.pbxproj"

[ -f "$PBXPROJ" ] || { echo "✗ Can't find project.pbxproj at $PBXPROJ"; exit 1; }

# The app target and the test target both carry these keys. Reading takes the
# first match — the app target's — and writing sets every one of them, which
# keeps the test bundle's version pinned to the app's rather than adrift.
current_build() {
    grep -m1 "CURRENT_PROJECT_VERSION = " "$PBXPROJ" | sed 's/.*= *//; s/;.*//'
}

current_marketing() {
    grep -m1 "MARKETING_VERSION = " "$PBXPROJ" | sed 's/.*= *//; s/;.*//'
}

set_build() {
    # -i '' because this only ever runs on macOS: an Xcode Cloud runner or a
    # developer's Mac. GNU sed's -i takes no argument and would fail here.
    sed -i '' "s/CURRENT_PROJECT_VERSION = .*;/CURRENT_PROJECT_VERSION = $1;/g" "$PBXPROJ"
}

set_marketing() {
    sed -i '' "s/MARKETING_VERSION = .*;/MARKETING_VERSION = $1;/g" "$PBXPROJ"
}

# Splits `1.2.3`, `1.2` or `1` into the three components, defaulting the ones
# that aren't written down. A two-part version is by far the most common here.
read_components() {
    version=$(current_marketing)
    MAJOR=$(echo "$version" | cut -d. -f1)
    MINOR=$(echo "$version" | cut -d. -f2)
    PATCH=$(echo "$version" | cut -d. -f3)
    [ -n "$MINOR" ] || MINOR=0
    [ -n "$PATCH" ] || PATCH=0
}

case "${1:-}" in
    --print)
        echo "$(current_marketing) ($(current_build))"
        ;;

    --build)
        [ -n "${2:-}" ] || { echo "✗ --build needs a number"; exit 1; }
        set_build "$2"
        echo "Build number → $2"
        ;;

    --bump-build)
        next=$(( $(current_build) + 1 ))
        set_build "$next"
        echo "Build number → $next"
        ;;

    --patch)
        [ -n "${2:-}" ] || { echo "✗ --patch needs a number"; exit 1; }
        read_components
        set_marketing "$MAJOR.$MINOR.$2"
        echo "Marketing version → $MAJOR.$MINOR.$2"
        ;;

    --bump-patch)
        read_components
        set_marketing "$MAJOR.$MINOR.$((PATCH + 1))"
        echo "Marketing version → $MAJOR.$MINOR.$((PATCH + 1))"
        ;;

    --bump-minor)
        read_components
        # Dropping the patch component rather than zeroing it: 1.2 reads better
        # than 1.2.0 in the App Store listing, and they mean the same thing.
        set_marketing "$MAJOR.$((MINOR + 1))"
        echo "Marketing version → $MAJOR.$((MINOR + 1))"
        ;;

    --bump-major)
        read_components
        set_marketing "$((MAJOR + 1)).0"
        echo "Marketing version → $((MAJOR + 1)).0"
        ;;

    *)
        sed -n '18,28p' "$0" | sed 's/^#  \{0,1\}//'
        exit 1
        ;;
esac
