# Store pictures

| # | Headline | Screen | Needs Pro | State |
|---|---|---|---|---|
| 1 | Sort your roll with a swipe. | Sort | No | Draft |
| 2 | Left to Trash. Right to undo. | Sort, after a swipe | No | Draft |
| 3 | Every trip in its album. | Albums | Yes | Draft |
| 4 | Find the clutter. You decide. | Home, lower part | Yes | Draft |
| 5 | Old days, back again. | Home | Yes | Draft |
| 6 | Find it by name, tag or date. | Search | Yes | Draft |
| 7 | Crop it. Fix it. Keep it. | Photo editor | Yes | No picture yet. Comes with the picture step |
| 8 | Private photos, locked away. | Locked | Yes | **Waits for Locked** |

- **Must be retaken after merging:** 4 and 5, because Home gets the camera button, and 3 if Albums shows the Locked tile.
- **Possible extras** (Apple allows 10): widgets, once built. The camera can't be shown from a simulator. It needs a real iPhone.
- If Locked is not Pro in the end, change it in `scripts/store_screenshots.py`, the description and the review notes.

## Sizes

| Set | Pixels | Needed |
|---|---|---|
| Medium, iPhone 18 Pro | 1206 × 2622 | **Required** |
| Large, iPhone 18 Pro Max | 1320 × 2868 | Made too, so large iPhones don't get other pictures scaled |
| iPhone Duo | 1398 × 2034 and 2007 × 2853 | Not now. **From April 2027** Apple requires them for apps built with the iOS 27.1 SDK or later. This app is built with Xcode 27.2, so plan them for the first update after that date |

PNG or JPEG, no transparency, 1 to 10 per size. Smaller iPhones get scaled versions.

## Taking the clean app pictures

Not run yet. It needs the 18 photos from `DEMO-PHOTOS.md` in `ci/store-photos/`.

1. After all features are merged, start it by hand:
   `gh workflow run ios.yml --ref ios-initial-build -f store_pictures=true`
   It replaces a build that is still running on the same branch.
2. It starts an iPhone Pro and a Pro Max simulator, removes Apple's sample photos, adds ours, and sets 9:41, full battery and full signal.
3. `StorePicturesUITests` fills the albums and takes each picture. It fails if any other photo is in the library. Normal builds skip it.
4. Download `store-pictures-medium` and `store-pictures-large`.

Screens open with the existing launch arguments: `-screenshotTab`, `-screenshotOnboardingSeen YES`, `-testPro YES`, `-sortFilter`, `-sortOrder`, `-lastSortedID`. No app code was changed.

**To add for Locked:** a test in `StorePicturesUITests` that opens the unlocked album and calls `picture("locked")`. Face ID needs a simulator command, or a debug launch argument from the Locked work.

## Building the store pictures

On Windows, with the two downloaded sets as `medium` and `large` in one folder:

```powershell
python scripts/store_screenshots.py C:\path\to\pictures C:\path\to\store
```

It stops if a picture is missing or has the wrong size. For a draft from any pictures, add `--draft`. Drafts carry a red DRAFT label. Headlines and colors are at the top of the script.

Draft pictures stay out of this public repository, because they show Apple's sample photos.
