#!/usr/bin/env bash
# Installs the built app on a simulator, adds sample media, and screenshots each screen.
# Usage: scripts/ci-screenshots.sh <simulator-udid> <path-to-MyRoll.app>
set -euo pipefail
UDID="$1"
APP="$2"
BUNDLE=com.myroll.gallery
OUT=screenshots
mkdir -p "$OUT"

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 || true
xcrun simctl addmedia "$UDID" ci/sample-media/* || true
xcrun simctl install "$UDID" "$APP"

shot() {
  local name="$1"; shift
  xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE" "$@"
  sleep 7
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png"
  echo "Saved $OUT/$name.png"
}

# Before access is granted
xcrun simctl privacy "$UDID" reset photos "$BUNDLE" || true
shot 01-permission

# With full access
xcrun simctl privacy "$UDID" grant photos "$BUNDLE"
shot 02-onboarding -screenshotOnboardingSeen NO
shot 03-home -screenshotOnboardingSeen YES -screenshotTab home
shot 04-sort -screenshotOnboardingSeen YES -screenshotTab sort
shot 05-search -screenshotOnboardingSeen YES -screenshotTab search
shot 06-albums -screenshotOnboardingSeen YES -screenshotTab albums
shot 07-you -screenshotOnboardingSeen YES -screenshotTab you
shot 08-viewer -screenshotOnboardingSeen YES -screenshotTab sort -screenshotOpenViewer YES
