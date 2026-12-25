#!/usr/bin/env bash
# Takes the clean app pictures for the App Store on a simulator. CI only, started by hand:
#   gh workflow run ios.yml --ref <branch> -f store_pictures=true
# Usage: scripts/store-pictures.sh medium|large
set -euo pipefail
SIZE="$1"
[ -n "${CI:-}" ] || { echo "This empties a simulator's photo library, so it runs only on CI."; exit 1; }

python3 -m venv .venv
.venv/bin/pip install --quiet pillow
.venv/bin/python scripts/prepare_demo_photos.py ci/store-photos demo-photos

UDID=$(python3 scripts/pick-simulator.py "$SIZE")
[ -n "$UDID" ]
xcrun simctl bootstatus "$UDID" -b
# A new simulator holds Apple's own sample photos, which can't be used in store pictures.
# The UI test counts the photos, so it fails if this ever stops working.
xcrun simctl shutdown "$UDID"
MEDIA="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Media"
rm -rf "$MEDIA/DCIM" "$MEDIA/PhotoData"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl addmedia "$UDID" demo-photos/*.jpg
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState discharging --batteryLevel 100 \
  --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4

set +e
TEST_RUNNER_STORE_PICTURES=1 xcodebuild -project MyRoll.xcodeproj -scheme MyRoll -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO -destination "id=$UDID" test \
  -only-testing:MyRollUITests/GrantPhotoAccessUITests -only-testing:MyRollUITests/StorePicturesUITests \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 180 -maximum-test-execution-time-allowance 900 \
  -resultBundlePath StorePictures.xcresult > store-pictures.log 2>&1
RESULT=$?
set -e
grep -E "error:|Test Case .* (passed|failed)|\*\* TEST" store-pictures.log || true

# Saved even after a failure: the pictures that worked, and what went wrong.
mkdir -p "screenshots/$SIZE"
[ -d StorePictures.xcresult ] || { tail -40 store-pictures.log; exit 1; }
xcrun xcresulttool export attachments --path StorePictures.xcresult --output-path pictures
python3 scripts/name-pictures.py pictures "screenshots/$SIZE"
ls -la "screenshots/$SIZE"
exit $RESULT
