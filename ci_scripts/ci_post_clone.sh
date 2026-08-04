#!/bin/sh
#
#  ci_post_clone.sh
#  Runs on the Xcode Cloud runner right after the repo is cloned, before
#  dependencies are resolved. Xcode Cloud finds this by convention: the folder
#  must be named ci_scripts at the repo root and the file must be executable.
#
set -e

echo "──────────────────────────────────────────────"
echo " myDeviceRecords — post-clone"
echo " workflow : ${CI_WORKFLOW:-unknown}"
echo " branch   : ${CI_BRANCH:-n/a}"
echo " tag      : ${CI_TAG:-n/a}"
echo " build    : ${CI_BUILD_NUMBER:-n/a}"
echo " xcode    : $(xcodebuild -version | head -1)"
echo "──────────────────────────────────────────────"

# The app has no third-party dependencies — nothing to install. This script
# exists to fail loudly if that ever stops being true, and to make the build
# environment visible in the logs when something goes wrong.

if [ -f "$CI_PRIMARY_REPOSITORY_PATH/Podfile" ]; then
    echo "Podfile found but CocoaPods is not installed on this runner."
    exit 1
fi

echo "No external dependencies to resolve."
