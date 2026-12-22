#!/usr/bin/env bash
# Screenshots the app on a simulator for CI.
# Usage:
#   scripts/ci-screenshots.sh before <udid> <path-to-MyRoll.app>   # install, add sample media, shoot the permission screen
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

if [ "$PHASE" = "before" ]; then
  APP="$3"
  xcrun simctl boot "$UDID" 2>/dev/null || true
  xcrun simctl bootstatus "$UDID" -b
  xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 || true
  xcrun simctl addmedia "$UDID" ci/sample-media/* || true
  xcrun simctl install "$UDID" "$APP"
  shot 01-permission -screenshotOnboardingSeen YES
else
  shot 02-onboarding -screenshotOnboardingSeen NO
  shot 03-home -screenshotOnboardingSeen YES -screenshotTab home
  shot 04-sort -screenshotOnboardingSeen YES -screenshotTab sort
  shot 05-search -screenshotOnboardingSeen YES -screenshotTab search
  shot 06-albums -screenshotOnboardingSeen YES -screenshotTab albums
  shot 07-you -screenshotOnboardingSeen YES -screenshotTab you
  shot 08-sort-grid -screenshotOnboardingSeen YES -screenshotTab sort -screenshotGridMode YES
  shot 11-sort-shortcuts -screenshotOnboardingSeen YES -screenshotTab sort -screenshotSortMenu YES
  shot 12-home-selected-photos -screenshotOnboardingSeen YES -screenshotTab home -screenshotAccess limited
  shot 13-albums-selected-photos -screenshotOnboardingSeen YES -screenshotTab albums -screenshotAccess limited
  shot 14-access-refused -screenshotOnboardingSeen YES -screenshotAccess denied
  xcrun simctl ui "$UDID" content_size accessibility-medium
  shot 09-home-large-text -screenshotOnboardingSeen YES -screenshotTab home
  shot 10-you-large-text -screenshotOnboardingSeen YES -screenshotTab you
  xcrun simctl ui "$UDID" content_size large
fi
