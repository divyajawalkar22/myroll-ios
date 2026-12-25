# MyRoll for iOS

The native SwiftUI version of MyRoll, a photo and video organizer. It is a separate project from the Android app (`../myroll-android`), and it keeps the same features, colors and privacy promise: media stays on the iPhone, with no account, analytics or cloud.

## How it's built (no Mac needed)

- **`project.yml`**: the project definition. [XcodeGen](https://github.com/yonaskolb/XcodeGen) turns it into `MyRoll.xcodeproj`, which is not stored in git.
- **GitHub Actions** (`.github/workflows/ios.yml`) runs on Apple's macOS machines for every push. It:
  1. generates the Xcode project,
  2. builds the app and runs the unit tests on an iPhone simulator,
  3. installs the app on the simulator with sample photos, and saves **screenshots** of each screen.
- **Seeing the results:** open the repo on GitHub, go to **Actions**, open the latest run, and download the **screenshots** file at the bottom of the page.

On a Mac: `brew install xcodegen && xcodegen generate && open MyRoll.xcodeproj`.

## Project layout

```
MyRoll/App/          App entry, tabs, colors (Theme.swift)
MyRoll/Models/       MediaItem, MediaAlbum, formatting and timeline helpers
MyRoll/Services/     PhotoLibrary.swift: all PhotoKit access (Android: MediaStoreRepository.kt)
MyRoll/Features/     One folder per tab: Home, Sort, Search, Albums, You, Onboarding, Common
MyRoll/Shared/       Code also used by the widgets and the Share Extension
MyRollWidgets/       Home Screen widgets
MyRollShare/         MyRoll in the share sheet of other apps
Config/              App Group entitlement, used when the app is signed
MyRollTests/         Unit tests
scripts/, ci/        CI helpers and sample media for screenshots
```

## How it differs from Android

| Android | iOS |
|---|---|
| Albums are folders, and an item is in exactly one | Albums are collections, and an item can be in several. **Move** adds the item to the new album and removes it from the album you're viewing. In Sort's "All" view it only adds. |
| Trash goes to Android's system Trash | iOS apps can't restore from "Recently Deleted". **MyRoll Trash** hides items inside the app, and *Delete* in You › MyRoll Trash removes them from the iPhone after iOS confirms. |
| Rename file | Not possible on iOS (Photos has no file names to rename) |
| Set as wallpaper | No iOS API for apps |
| Sort by size | Not yet (reading file sizes is slow on iOS) |

## Status

- **Done:** permission flow, onboarding, Home, Sort grid and full-screen sorter (swipe up/down/left, favorite, move with recent albums, share, undo), Albums (create, browse, iPhone smart albums), Search (album names and timeline by month), You (favorites, MyRoll Trash with restore and delete, settings, help, privacy).
- **Next:** private tags and tag search, album covers and reordering, crop/rotate and video trim, duplicate/similar/blurry review, Share Extension, signing and TestFlight.

## Releasing (later)

This needs a paid Apple Developer account ($99/year). After that, we add fastlane for signing and TestFlight uploads to this workflow, so builds can be installed on a real iPhone.
