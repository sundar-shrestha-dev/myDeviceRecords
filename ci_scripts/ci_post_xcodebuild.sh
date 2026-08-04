#!/bin/sh
#
#  ci_post_xcodebuild.sh
#  Runs after each xcodebuild action completes.
#
set -e

echo "Action '${CI_XCODEBUILD_ACTION:-unknown}' finished with result: ${CI_XCODEBUILD_EXIT_CODE:-0}"

# On a successful archive, leave a note in the log identifying exactly what
# was produced — useful when several builds land in TestFlight together.
if [ "$CI_XCODEBUILD_ACTION" = "archive" ] && [ -n "$CI_ARCHIVE_PATH" ]; then
    echo "Archived: $CI_ARCHIVE_PATH"
    echo "Version ${CI_BUILD_NUMBER:-?} from ${CI_BRANCH:-${CI_TAG:-detached}}"
fi

# Xcode Cloud collects test results automatically; this only surfaces the
# location in the log for a faster jump when something failed.
if [ "$CI_XCODEBUILD_ACTION" = "test-without-building" ] || [ "$CI_XCODEBUILD_ACTION" = "test" ]; then
    echo "Test results: ${CI_RESULT_BUNDLE_PATH:-see Xcode Cloud UI}"
fi
