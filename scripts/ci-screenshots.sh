#!/usr/bin/env bash
# Screenshots the app on a simulator for CI.
# Usage:
#   scripts/ci-screenshots.sh media  <udid>                        # wait for the simulator and add sample media
#   scripts/ci-screenshots.sh before <udid> <path-to-MyRoll.app>   # install, shoot the permission screen
#   scripts/ci-screenshots.sh after  <udid>                        # after the UI test granted photo access
set -euo pipefail
PHASE="$1"
UDID="$2"
BUNDLE=com.myroll.gallery
OUT=screenshots
mkdir -p "$OUT"

shot() {
  local name="$1"; shift
  xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE" "$@"
  sleep 7
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png"
  echo "Saved $OUT/$name.png"
}

step() { echo "$(date +%T) $*"; }

if [ "$PHASE" = "media" ]; then
  step "Waiting for the simulator"
  xcrun simctl bootstatus "$UDID" -b
  step "Adding sample media"
  xcrun simctl addmedia "$UDID" ci/sample-media/*
  step "Sample media added"
elif [ "$PHASE" = "before" ]; then
  APP="$3"
  xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 || true
  step "Installing"
  xcrun simctl install "$UDID" "$APP"
  step "Installed"
  shot 01-permission -screenshotOnboardingSeen YES
  # Xcode can close an app at once only when Xcode opened it. Left open, this one took the first
  # UI test up to 112 seconds to close, and once it never closed, so no test could see any photos.
  xcrun simctl terminate "$UDID" "$BUNDLE"
  step "Closed"
else
  shot 02-onboarding -screenshotOnboardingSeen NO
  shot 03-home -testPro YES -screenshotOnboardingSeen YES -screenshotTab home
  shot 04-sort -testPro YES -screenshotOnboardingSeen YES -screenshotTab sort
  shot 05-search -testPro YES -screenshotOnboardingSeen YES -screenshotTab search
  shot 06-albums -testPro YES -screenshotOnboardingSeen YES -screenshotTab albums
  shot 07-you -testPro YES -screenshotOnboardingSeen YES -screenshotTab you
  shot 08-sort-grid -testPro YES -screenshotOnboardingSeen YES -screenshotTab sort -screenshotGridMode YES
  shot 11-sort-shortcuts -testPro YES -screenshotOnboardingSeen YES -screenshotTab sort -screenshotSortMenu YES
  shot 12-home-selected-photos -testPro YES -screenshotOnboardingSeen YES -screenshotTab home -screenshotAccess limited
  shot 13-albums-selected-photos -testPro YES -screenshotOnboardingSeen YES -screenshotTab albums -screenshotAccess limited
  shot 14-access-refused -testPro YES -screenshotOnboardingSeen YES -screenshotAccess denied
  shot 15-home-without-pro -testPro NO -screenshotOnboardingSeen YES -screenshotTab home
  xcrun simctl ui "$UDID" content_size accessibility-medium
  shot 09-home-large-text -testPro YES -screenshotOnboardingSeen YES -screenshotTab home
  shot 10-you-large-text -testPro YES -screenshotOnboardingSeen YES -screenshotTab you
  xcrun simctl ui "$UDID" content_size large
fi
