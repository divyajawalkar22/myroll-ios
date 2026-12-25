# MyRoll: Android to iOS parity

Phase 1 analysis. Written 2026-12-22, then updated after an independent review. No iOS app code was changed.

**Sources**
- Android: branch `feat/rebrand-phase1`, commit `a96d5ef`, app version 1.1.0 (code 8). Read only.
- iOS: `myroll-ios`, commit `2a2d844` (build 6).
- Apple: pages listed in section 12, read on 2026-12-22.

**How to read the paths**
- `A/` means `app/src/main/java/com/myroll/gallery/` in the Android project.
- `i/` means `MyRoll/` in this repo.

**Status words**
- **Same**: works the same way for the user.
- **Adapted**: same purpose, changed to fit iOS.
- **Not possible**: iOS does not allow it. The closest alternative is given.

Parts marked *general iOS knowledge* were not confirmed on an Apple page and must be proven on a real iPhone.

---

## 1. Main findings

1. **Android is native Kotlin with Jetpack Compose, not cross-platform.** There is no Flutter, React Native or Kotlin Multiplatform code to reuse, so a native Swift app is the right choice.
2. **This repo already holds a working iOS app** (about 5,000 lines of Swift). It copies an older Android design. The best path is to extend it, not start again.
3. **There is no backend, account, login, ads or analytics.** The Android app does not even request internet access. Nothing needs to connect to a server.
4. **Most features can be matched.** The main ones iOS blocks are renaming the real file, setting the wallpaper, and skipping Apple's delete confirmation.
5. **Four areas need a different design on iOS:** Trash, albums, Locked, and background work for widgets and notifications.

---

## 2. Tech stack

| Area | Android | iOS (existing, or proposed) |
|---|---|---|
| Language and UI | Kotlin, Compose, Material 3 (`app/build.gradle.kts`) | Swift, SwiftUI (existing) |
| Structure | One activity, ViewModels, repositories, hand-written dependency container (`A/di/AppContainer.kt`) | `@Observable` services today. Proposed: one view model per feature (MVVM) |
| Supported versions | minSdk 29, targetSdk 36 | iOS 17.0 (existing, `project.yml`) |
| Photos | MediaStore (`A/data/media/MediaStoreRepository.kt`) | PhotoKit (existing, `i/Services/PhotoLibrary.swift`) |
| Video playback | Media3 ExoPlayer (`A/core/ui/media/VideoPlayer.kt`) | AVPlayer (existing) |
| Video export | Media3 Transformer (`A/data/edit/MediaEditProcessor.kt`) | AVFoundation |
| Photo rendering | Android graphics (`A/data/edit/PhotoEditRenderer.kt`) | Core Image / Metal |
| Camera | CameraX, Camera2, OpenGL (`A/feature/camera/`) | AVFoundation, Metal |
| Background work | WorkManager | WidgetKit timelines and scheduled local notifications |
| Widgets | Glance (`A/feature/widgets/`) | WidgetKit |
| Payments | Play Billing 8.3.0 (`A/data/billing/MyRollBilling.kt`) | StoreKit 2 |
| Unlock | AndroidX Biometric (`A/feature/locked/LockedAuth.kt`) | LocalAuthentication and Keychain |
| Third-party packages | AndroidX and Google libraries only | **None needed.** XcodeGen is a build tool and is not shipped in the app |

### Minimum iOS version: keep iOS 17

- The existing app already uses `@Observable`, which needs iOS 17. Going lower means rewriting its state handling.
- Going higher would drop phones without making any listed feature possible that iOS 17 lacks.
- Apple's figures from 7 June 2026 show iOS 26 on 79% of iPhones. Apple does not publish an iOS 17 figure, so the exact share gained by supporting it is unknown.
- Newer features are added only where available. For example, using the volume buttons as a shutter needs iOS 17.2.
- **Limit:** the `xcode-27` machine lists only iOS 27 simulators. Older ones, from iOS 18.5, are on GitHub's other Mac machines, and iOS 17 is on none of them. Test an older iOS version at milestones. An iOS 17 phone or a separately downloaded simulator is needed to prove iOS 17 works.

---

## 3. Screens and navigation

### Startup

Order: launch screen, onboarding (first run), photo access, main tabs. `A/MainActivity.kt`, `A/MyRollApp.kt`

Onboarding steps (`A/feature/onboarding/Onboarding.kt`): Hook, Mission, Practice (5 tasks), Tour, Access, Manage media (Android only), Roll, Unlock. The mission the user picks sets the first tab they see.

### Tabs

Order: **Home, Search, Sort (centre, lime), Albums, You.** The default is Sort. `A/navigation/BottomNavigation.kt`, `A/navigation/Destinations.kt`

- The bar is a floating pill with icons only. You shows the user's avatar. It hides while scrolling down.
- Holding Sort offers Shuffle, Screenshots, Videos and Favorites.
- Tapping Home again refreshes it. Tapping Sort again always switches to a new Shuffle, from the top. Pulling down on the first item keeps the current order, and reshuffles only if it is already Shuffle (`A/feature/sort/SortViewModel.kt`).
- Swiping right on Home opens the camera. Swiping in from the right edge on You opens Settings.

### Screens

| Screen | What it holds | Android source |
|---|---|---|
| Home | Camera and search buttons, circles (Surprise me, Continue, Memory, Favorites, Today), activity card, Memories, Clean up, Get Pro, Recently added, Trash reminder, Albums | `A/feature/home/HomeScreen.kt` |
| Sort | Full-screen viewer, or a 3-column grid with multi-select | `A/feature/sort/SortScreen.kt` |
| Search | Names, albums and tags; tag chips; Favorites; Videos; timeline with year rail; calendar | `A/feature/search/SearchScreen.kt` |
| Albums | Albums and Photos views; grid of 1 to 3 columns, or list | `A/feature/albums/AlbumsScreen.kt` |
| You | Avatar, counts, storage bar; Favorites, Tagged and Trash tabs | `A/feature/profile/ProfileScreen.kt` |
| Settings | Notifications, MyRoll Pro, Privacy & Safety, Help, Guidelines | `A/feature/settings/SettingsScreen.kt` |
| Library lists | Recently added, a day, a month, a collection, old screenshots, Favorites, Trash, Review | `A/feature/library/MediaLibraryScreen.kt` |
| Trash viewer | Full-screen pages with "Gone in n days" | `A/feature/library/TrashViewer.kt` |
| Photo and video editor | Section 5 | `A/feature/editor/` |
| Camera | Section 5 | `A/feature/camera/CameraScreen.kt` |
| Locked | Private photos behind the phone lock | `A/feature/locked/LockedScreen.kt` |
| MyRoll Pro | Lock screens, Pro page, "You're Pro." | `A/feature/pro/ProPaywall.kt` |
| Sheets | Album picker, tags, rename, save choice, profile name, avatar, session recap, details, shared import | `A/navigation/MyRollShell.kt` |

### Main user flows

1. **Sort:** open Sort, swipe up or down to browse, left to Trash, right to undo. Leaving after a real session shows a recap.
2. **File into an album:** tap Move for the picker, or hold Move and slide onto a recent album.
3. **Clean up:** Home, Clean up, pick a group, select, Trash.
4. **Look back:** Home, Memories or a circle, viewer.
5. **Edit:** viewer, Edit, change, save as Replace original or Save a copy.
6. **Lock:** album picker, Locked, unlock, copy in, original deleted.
7. **Share in:** another app, Share to MyRoll, choose an album.
8. **Buy:** tap a Pro feature, lock screen, Pro page, purchase, celebration.

**iOS navigation:** a tab bar, a `NavigationStack` in each tab, and system sheets. Android's back button becomes the back chevron and the swipe from the left edge. The camera swipe on Home must start away from that edge so the two do not clash.

---

## 4. Data, storage, APIs and login

### Models

| Model | Android source | iOS |
|---|---|---|
| Media item, album | `A/data/media/MediaModels.kt` | Exists: `i/Models/MediaModels.swift` |
| Tag, tag suggestion, album cover | `A/data/metadata/LocalMetadataStore.kt` | Partly exists: `i/Services/MetadataStore.swift` |
| Photo edit | `A/data/edit/PhotoEditSpec.kt` | New |
| Review result | `A/domain/review/GalleryReviewAnalyzer.kt` | New |
| Locked item | `A/data/locked/LockedRepository.kt` | Exists: `i/Services/Locked/` |

**Key difference:** an Android album is a folder, and a photo sits in exactly one. An iOS album is a list, and a photo can be in several.

### Storage

| Data | Android | iOS |
|---|---|---|
| Tags, tag list, covers | SQLite `gallery_metadata.db`, version 3 | The existing JSON file, extended. Move to SQLite only if tests on large libraries show it is slow |
| Settings, profile, order, progress | Preferences `gallery_sort` (`A/data/preferences/UserPreferences.kt`) | UserDefaults and the JSON file |
| Trash order | Preferences `trash_recency` | Part of MyRoll Trash |
| Interrupted replace | Preferences `media_replace_recovery` (`A/data/media/MediaOutputRepository.kt`) | Not needed. PhotoKit saves an edit as one change and keeps the original |
| Locked files | App folder `files/locked/` and `index.json`. **Not encrypted** | `Application Support/Locked`, encrypted. One folder and one note (`item.json`) for each item, so one damaged file can't take the others with it |
| Pro status | Preferences `myroll_billing` | Read from StoreKit each time |
| Camera settings | Preferences `myroll_camera` | UserDefaults |
| Notification choice | Preferences `myroll_notifications` | UserDefaults |
| Shared with widgets and the Share Extension | Not needed | App Group: ids of trashed items, Pro on or off, album order, and ids of items shared without Pro. No photos |

Android turns system backup off (`android:allowBackup="false"`). On iOS, tags and settings can be included in the user's iCloud or computer backup.

**A backup alone is not enough.** Tags, Trash, covers and album order are saved under Apple's local ID (`i/Models/MediaModels.swift`), which only works on one device. On a new iPhone they would no longer match any photo.

Fix, in build step 1:
- Also save Apple's cloud ID (`PHCloudIdentifier`, iOS 15 or later), and match items again after a restore. Lookups are slow, so do them in batches.
- This only covers items in iCloud Photos. Help text must say so.
- **Never remove a Trash entry just because its photo cannot be found.** Hide the entry and keep it. Remove it only when the user restores the photo, or when MyRoll deletes it successfully. After a restore, match cloud IDs again on later launches, because iCloud Photos may still be downloading. Today `i/Services/PhotoLibrary.swift` removes them whenever a photo is not visible, so switching to selected photos wipes the Trash list.

Locked files and their backup rule are in section 5.

### APIs, backend and login

- **Backend and network APIs:** none. Searching the Android code for network libraries returned nothing.
- **Login:** none. The only unlock is the phone's own lock, for Locked.
- **Tokens:** none, so Keychain is used only for the Locked key.
- **Outside links:** Instagram, X, LinkedIn and email (`A/feature/settings/SettingsScreen.kt`).

---

## 5. Business rules to match

### Library, albums and tags

| Rule | Value | Source |
|---|---|---|
| Orders | Newest, Oldest, Largest, Smallest, Shuffle (stable while scrolling) | `A/domain/library/MediaOrdering.kt` |
| Filters | All, Photos, Videos | same |
| Album name | Up to 48 characters, spaces tidied, no duplicates ignoring case | `A/domain/library/AlbumCatalog.kt` |
| Album order | User's order, then recently used, then newest item, then name | same |
| Tags | Up to 4 per item, 32 characters each, duplicates ignored regardless of case | `A/feature/tags/TagEditorSheet.kt` |
| Tag suggestions | Pinned, then last used, then name. Rename merges; delete removes everywhere | `A/data/metadata/LocalMetadataStore.kt` |

### Sorting gestures

| Gesture | Rule | Source |
|---|---|---|
| Swipe left | Trash at 26% of the width, clearly sideways | `A/feature/sort/viewer/ViewerMotion.kt` |
| Swipe right | Undo, up to the last 10 actions | `A/feature/sort/SortViewModel.kt` |
| Swipe up or down | Next or previous | `A/feature/sort/viewer/MediaStage.kt` |
| Pull down on the first item | Refresh | same |
| Double tap, pinch | 2×, up to 8× | `A/core/ui/media/MediaImages.kt` |
| Hold a video | 2× speed; slide up to lock it | `A/core/ui/media/VideoPlayer.kt` |
| Hold a Live photo | Plays it | `A/feature/sort/viewer/LivePhoto.kt` |
| Hold Move | 3 recent albums and All | `A/feature/sort/viewer/MediaStage.kt` |
| Recap | 5 or more cleared, or 30 or more seen with at least 2 cleared | `A/feature/sort/SortViewModel.kt` |

**Undoing a move:** record which albums the item was in before the move, and undo only what the move changed. The iOS app has a bug here today: undo always removes the item from the target album, even if it was already in it (`undoMove` in `i/Services/PhotoLibrary.swift`).

### Trash everywhere

Trashed items must not appear in widgets, notifications, Memories, Clean up, search or counts. The Trash list itself stays in the app's own storage, so a missing App Group can never lose it. A copy of only the ids goes to the App Group for widgets (`i/Models/TrashLedger.swift`). A widget that cannot read that copy shows no photos.

### Locked safety rules

Android copies first, checks, deletes the original, then settles anything interrupted (`A/data/locked/LockedRepository.kt`). iOS keeps that order and adds encryption.

1. **Copy everything:** original, edits, Live Photo video, RAW, date, location, favorite and album membership.
2. **Check before deleting:** decrypt the private copy and compare it with the original before asking to delete the original.
3. **If the user refuses the delete:** remove the private copy.
4. **If the result is unclear:** keep both. With selected-photos access, "not found" does not mean "deleted".
5. **After a crash:** settle unfinished items on the next launch.
6. **Unlocking:** create the new library item and confirm it before removing the private copy.
7. **Key:** kept in Keychain, readable while the phone is unlocked, and able to move to a new iPhone. It is not tied to the passcode or to the current Face ID setup, because either could destroy it. Face ID or the passcode still guards the screen.
8. **Backup:** the encrypted files are included in backups. Apple moves this kind of key to a new iPhone with **encrypted computer** backups. Apple's [iCloud Backup page](https://support.apple.com/guide/security/security-of-icloud-backup-sec2c21e7f49/web) says that keychain can be restored only to the same device, so the app tells users not to count on iCloud Backup.
9. **If the key is missing:** show a clear error and never delete the files.
10. **Before the first lock:** warn that deleting MyRoll deletes these photos. Offer "Unlock all".

### Review and memories

| Check | Rule | Source |
|---|---|---|
| Exact copies | Same size and SHA-256 | `A/domain/review/GalleryReviewAnalyzer.kt` |
| Similar shots | 64-bit picture hash, at most 9 bits apart, within 6 hours | same |
| Blurry | Sharpness score under 35 | same |
| Large files | 50 MB or more | same |
| Range | **Newest 300 items only** | `A/domain/review/GalleryReviewer.kt` |
| Old screenshots | Older than 30 days, whole library | `A/feature/home/HomeMemories.kt` |

### Photo editor

Tabs: Auto, Crop, Adjust, Filters, Markup. `A/feature/editor/PhotoEditorScreen.kt`

- Crop: Free, Original, 1:1, 4:5, 16:9, 9:16; rotate; flip; straighten up to 45° (`A/feature/editor/CropGeometry.kt`).
- Adjust: brightness, contrast, saturation, warmth, tint, shadows, highlights, sharpen, vignette.
- Filters: Original, Vivid, Warm, Cool, Mono, Fade, Film, Noir, with strength.
- Markup: pen and highlighter, 6 colours. Up to 60 undo steps. Hold to compare.
- Exact formulas to copy: `A/data/edit/PhotoEditRenderer.kt`.

### Video editor

Trim (at least 1 second), rotate, mute. `A/feature/editor/MediaEditorDialog.kt`, `A/data/edit/MediaEditProcessor.kt`

### Camera

- Photo and Video. Aspects 3:4, 9:16, 1:1, 4:3, 16:9. Timer off, 3 or 10 seconds. Frame lines 28, 35 and 50 mm that crop the saved photo. `A/feature/camera/CameraOptions.kt`
- White balance pad, exposure, manual shutter and ISO, 30 or 60 fps, grid, level, zoom dial.
- Orange date stamp in the form `’YY MM DD`, burned into the photo.
- Flash on or off, front and back switch, tap to focus, last-shot thumbnail (`A/feature/camera/CameraScreen.kt`).
- No location is saved.

### MyRoll Pro

One lifetime purchase, `myroll_lifetime`. No trial, subscription or limits on free use. `A/data/billing/MyRollBilling.kt`

| Free | Pro |
|---|---|
| Browse, Trash, undo, restore, delete | Favorites |
| Share out | Move, create albums, share in |
| Orders, filters, grid | Tags |
| Browse and reorder albums, change cover | Photo and video editor, rename |
| Recently added, profile, notifications | Search, Memories, Clean up, Camera, Locked |

- **iOS differs, decided by the owner on 2026-12-25: Favorites and the basic camera are free.** [App Review Guideline 4.10](https://developer.apple.com/app-store/review/guidelines/) bans charging for built-in features and names the camera. The basic camera means taking and saving photos and videos. Whether MyRoll's own camera tools (manual controls, looks, frame lines) belong to Pro is decided in step 11.
- Gates are in `A/navigation/MyRollShell.kt` and `A/feature/pro/ProFeatures.kt`.
- Someone who stops being Pro can still open Locked if it has items. **iOS must keep this rule**, so photos are never held behind a payment.
- Real prices come from Google Play. The code holds $9.99 (regular) and $6.99 (launch) only as planned prices shown in test builds (`A/feature/pro/ProPaywall.kt`). They are not a decision for iOS.

---

## 6. System features

### Permissions

| Android (`app/src/main/AndroidManifest.xml`) | iOS |
|---|---|
| Read images and videos | Photo library, read and write. Exists |
| Selected photos only | Limited Photos access, with a "choose more" button |
| `MANAGE_MEDIA` | No equivalent. Drop the step |
| `ACCESS_MEDIA_LOCATION` | Not needed |
| Notifications | Notification prompt. Android asks during Manage media, which iOS drops, so iOS asks when the user turns notifications on in Settings |
| Camera | Camera prompt, when the camera first opens |
| Microphone | Microphone prompt, when Video is first chosen |
| Biometric | Face ID purpose text, when Locked first opens |

Each prompt appears only when its feature is first used.

### Everything else

| Area | Android | Source |
|---|---|---|
| Notifications | One a day around 20:00: memories (3 or more photos on this date) or cleanup (20 or more old screenshots). Choices: daily, every few days, memories only, off | `A/data/notifications/DailyNotifications.kt` |
| Background work | Notification worker; widget refresh at 00:05 and when new photos arrive | `A/feature/widgets/WidgetUpdates.kt` |
| Widgets | Memory 2×2, Today 2×2, On this day 4×2 | `A/feature/widgets/MyRollWidgetsUi.kt` |
| Ads | None | |
| Analytics and tracking | None | |
| Payments | Google Play, one-time purchase | `A/data/billing/MyRollBilling.kt` |

---

## 7. Design, text and languages

### Colours (`A/core/designsystem/Color.kt`)

| Token | Hex | iOS today |
|---|---|---|
| Ink (background) | `#0A0A0B` | Old `#11130F` |
| Panel | `#17171A` | Old `#1A1D18` |
| PanelRaised | `#2A2A2F` | Old `#252920` |
| Stage | `#050506` | Old `#080908` |
| Lime / Volt (accent) | `#D4FF3F`, with Ink text on it | Old `#C8F36A` |
| SoftWhite | `#F5F5F2` | Old `#F3F3EC` |
| Muted | `#A3A3AB` | Old `#B0B4A8` |
| Heart | `#FF3B5C` | Old `#FF718B` |
| Danger | `#FF6B6B` | Same |
| Video blue | `#5A78FF` | Same |

- **Dark only** on Android. There is no light theme to copy.
- **Font:** the system font, 9 to 38 sp (`Type.kt`). iOS uses San Francisco through text styles, so Dynamic Type works.
- **Spacing:** 16 side margins, 54-high buttons, 48 minimum touch size (`Spacing.kt`). Corners 4 to 30 (`Shape.kt`).
- **Logo:** the "Lift" mark, `brand/logo/myroll-app-icon.svg` and `myroll-mark.svg`. The iOS app still has the old ribbon logo.
- **Icons:** Material icons on Android, SF Symbols on iOS.

### Text and languages

- **English only.** Apart from widget names in `res/values/widget_strings.xml`, text is written directly in the Kotlin files.
- iOS will use a String Catalog from the start, so languages can be added later.
- Text that mentions Android, Google Play or a fingerprint must be reworded. This includes the Pro page's refund and "New phone?" answers. Apple rule 2.3.10 does not allow references to other mobile platforms.

### Images

The app uses sample photos in onboarding, the photo access screen and the Pro page (`res/drawable-nodpi`). The Android `CLAUDE.md`, section 10, says every photo shown must be owned or properly licensed before public launch. The owner confirmed on 2026-12-25 that they have the rights to the onboarding photos.

---

## 8. Parity table

"iOS today" shows whether the existing iOS app already has it: ✅ yes, ◐ older or partial version, ✗ no.

### Launch and navigation

| Android feature | iOS equivalent | Status | iOS today | Notes |
|---|---|---|---|---|
| Launch screen | iOS launch screen | Same | ✅ | Logo on the app's background colour. No splash animation after it, like Android |
| New onboarding | Same steps in SwiftUI | Adapted | ✅ | Drops Manage media. The button before Apple's photo prompt says "Continue"; "Not now" appears only after a refusal. The tour shows only what the real iOS screens have. A swipe from the left edge goes back. The practice round says "to free up", because Trash frees space only once it is emptied. With selected photos, the album count is left out |
| Manage media step | None | Not possible | ✗ | iOS has no permission that skips its confirmations. Fix: group many changes into one confirmation |
| Photo access, full or selected | PhotoKit authorization | Same | ✅ | "Choose more" is on Home, Search, Sort and in Settings. With selected photos only, iOS hides all albums and blocks creating them, so Albums explains this and links to Settings |
| Five tabs with Sort in the centre | Tab bar | Adapted | ✅ | The bar stays put while VoiceOver is on |
| Hold Sort for shortcuts | Hold and slide, or hold and tap | Same | ✅ | The Pro limit on Screenshots comes with Pro (step 8). Favorites stays free on iOS. VoiceOver offers them as actions |
| Back button | Back chevron, edge swipe | Adapted | ✅ | |

### Sort and viewer

| Android feature | iOS equivalent | Status | iOS today | Notes |
|---|---|---|---|---|
| Browse, zoom, full screen | SwiftUI gestures | Same | ✅ | Zoom to 8×. VoiceOver users go through items and trash them with its own actions |
| Swipe left to Trash | Same gesture | Adapted | ✅ | See Trash below |
| Swipe right to undo | Same gesture | Same | ✅ | Ignores both edges, like Android. Also a button under Share |
| Session recap, action stamps | SwiftUI | Same | ✅ | An undone item no longer counts in the recap. The recap says that Trash frees space only once it is emptied |
| All, Photos, Videos; Newest, Oldest | Same | Same | ✅ | |
| Largest, Smallest | Cached file sizes | Adapted | ✅ | Read in the background the first time one of these orders is chosen, then remembered. iOS 27 has a public size value (`dataSize`). Older versions measure the file with public methods, which is slower. Items without a known size, such as those only in iCloud, come last |
| Shuffle | Same maths | Same | ✅ | |
| Favorite | Photos app favorite | Same | ✅ | Also shows in Apple Photos |
| Move to album | Add to the album | Adapted | ✅ | A photo stays in the main library and can be in several albums. The next photo shows at once |
| Hold Move for recent albums | Same gesture | Same | ✅ | |
| Share | Share sheet | Same | ✅ | Live Photos are shared with their moving part. Apple does not document this for the share sheet, so it needs a check on a real iPhone |
| Reels-style video player | AVPlayer | Same | ✅ | No buttons while playing, only a thin lime line. Tap starts and pauses; double-tap or pinch zooms. Holding plays at 2×, and sliding up 56 pt locks it. Dragging the line hides the caption and shows a small picture and the time. Android's "Open with…" for videos that can't play has no iOS equivalent; the user can share the video instead |
| Sound on or off | AVPlayer | Same | ✅ | Small button just above play, shown only while paused. The choice is remembered. Muted videos leave the user's music playing. Never changes the phone's volume |
| Motion photos | Live Photos | Same | ✅ | Hold to play, without sound. Loads once a photo has settled on screen |
| Details sheet | PhotoKit | Same | ✅ | Also lists the tags. Edit joins the caption with the editors (step 7), and the MyRoll-only title with tags (step 4) |
| Rename file | A MyRoll-only title | **Not possible** | ✗ | iOS gives the original name as read-only. The title would be used in MyRoll and its search, not in Apple Photos |
| Set as wallpaper | Share sheet | **Not possible** | ✗ | iOS has no wallpaper function for apps. The user can share or open the photo in Apple Photos and set it there |
| Grid with multi-select | Grid | Same | ✅ | |

### Trash

| Android feature | iOS equivalent | Status | iOS today | Notes |
|---|---|---|---|---|
| Move to system Trash | MyRoll Trash inside the app | Adapted | ✅ | Items are hidden in MyRoll but stay in Apple Photos until deleted |
| Restore | Unhide | Same | ✅ | |
| Delete permanently | PhotoKit delete | Adapted | ✅ | Apple asks for confirmation, then keeps items in Recently Deleted. With iCloud Photos on, the delete reaches the user's other devices too. Warn them *(general iOS knowledge)* |
| "Gone in n days" | "In Trash for n days" and a reminder | Adapted | ✗ | iOS will not let an app delete without the user, so nothing can vanish by itself |

**Why not Apple's Recently Deleted?** Apps cannot read it or restore from it *(general iOS knowledge)*. Using it would mean an Apple pop-up on every swipe and no undo.

**What users must be told:** putting something in MyRoll Trash frees no space until they empty it.

### Albums and tags

| Android feature | iOS equivalent | Status | iOS today | Notes |
|---|---|---|---|---|
| Albums from folders | Apple Photos albums | Adapted | ✅ | |
| Create album | PhotoKit | Same | ✅ | |
| Grid, list, reorder, cover | Stored in MyRoll | Same | ✅ | Order and cover do not change in Apple Photos |
| New Albums design and Photos view | SwiftUI | Same | ✅ | iCloud Shared Albums and iOS's own albums follow below. The Locked tile sits before "New album" |
| "MyRoll Camera" folder | "MyRoll Camera" album | Adapted | ✅ | With selected photos only, iOS blocks albums, so shots go to the library without one |
| (none) | iCloud Shared Albums, view only | iOS only | ✅ | Keep |
| Tags: add, remove, pin, suggest | Same rules | Same | ✅ | At most 4 on a photo |
| Tags: rename, merge, delete everywhere | Same rules | Same | ✅ | Hold a tag in the tag sheet |

### Home, search and profile

| Android feature | iOS equivalent | Status | iOS today | Notes |
|---|---|---|---|---|
| New Home and circles | SwiftUI | Same | ✅ | The Get Pro card (step 8) appears with that feature. "Recently added" goes by the date taken |
| Activity card, 104 weeks | SwiftUI | Same | ✅ | |
| Memories | PhotoKit dates | Same | ✅ | |
| Clean up: copies, similar, blurry, large | CryptoKit | Same | ✅ | Checks the newest 300, like Android. Photos stored only in iCloud are skipped and counted, not downloaded silently |
| Old screenshots | PhotoKit screenshots | Same | ✅ | iOS marks screenshots reliably |
| Search by name, album, tag | Same | Same | ✅ | |
| Tag chips, calendar | SwiftUI | Same | ✅ | |
| Year rail | SwiftUI | Same | ✅ | On the right edge, like the new Android design |
| Profile, avatar | Photo picker | Same | ✅ | |
| Storage bar in bytes | Cached file sizes | Adapted | ✅ | Shows counts until sizes are ready |
| Settings, Help, Guidelines | SwiftUI | Same | ◐ | New text, privacy policy link |

### Editor and camera

| Android feature | iOS equivalent | Status | iOS today | Notes |
|---|---|---|---|---|
| Photo editor | Core Image / Metal | Same | ✅ | Same formulas, so results match |
| Save a copy | New photo | Same | ✅ | Full size (Android stops at 16 megapixels). Keeps date, place and camera details |
| Replace original | PhotoKit edit | Adapted | ✅ | **Better than Android:** Apple keeps the original and it can be reverted. Apple asks the user to confirm each edit. Reword "can't be undone". Keep date and location. Offer only Save a copy when Live Photo motion would be lost |
| Video trim, rotate, mute | AVFoundation | Same | ✅ | Copied without quality loss where the video allows it |
| Camera photo and video | AVFoundation | Same | ✅ | Written, but not yet tried on a real iPhone, and a simulator has no camera. Photos up to 24 megapixels, videos as .mov. A shot stays in MyRoll until Apple Photos has it, and is tried again. A call stops only the sound |
| Manual controls, white balance, stamp, frame lines | AVFoundation, Core Image | Same | ✅ | Limits differ by iPhone. Shutter speed and ISO use one lens at a time, so they are chosen before a video starts. All free for now: `CameraTool.needingPro` is the one place to change that |
| Zoom .5×, 1×, 2×, 5× | Lenses on that iPhone | Adapted | ✅ | Shows only what the phone has |
| Volume button shutter | Apple's capture event | Adapted | ✅ | iOS 17.2 or later |
| Shutter sound | System sound | Adapted | ✅ | Turning it off needs iOS 18, and not every phone or region supports it |

### Private, system and paid

| Android feature | iOS equivalent | Status | iOS today | Notes |
|---|---|---|---|---|
| Locked | Private folder and Face ID | Adapted | ✅ | Encrypted (AES-GCM, `i/Services/Locked/`), which Android's is not. Follows the safety rules in section 5. iOS adds a warning before the first lock, Unlock all, and clear messages for a missing key. Needs a passcode on the iPhone. Bursts can't be locked, because deleting one shot removes the others. Not yet run on a real iPhone |
| Original removed when locked | PhotoKit delete | Adapted | ✅ | iOS asks each time, once for a whole selection. The app says the original stays in Recently Deleted until cleared there |
| Widgets | WidgetKit, 3 widgets | Adapted | ✅ | Same content, look and tap targets. Fixed sizes: two small, one medium. On a small widget the whole widget is one button. The Memory title uses the photo's album, because iOS has no folders. Without the App Group they show only "Open MyRoll to start". Needs a check on a real iPhone |
| Widget updates on new photos | Updates when MyRoll closes or changes something, at midnight, and every 30 minutes for Today | Adapted | ✅ | iOS cannot wake a widget for each new photo, and may update later than asked |
| Daily notification | The next 14 days, scheduled in advance | Adapted | ✅ | iOS does not promise daily background work, so the days are prepared again whenever MyRoll opens, changes or closes. After two weeks without opening MyRoll they stop. Tapping opens MyRoll, like Android. Free users get only cleanup reminders |
| Hidden text on the lock screen | iOS "Show Previews" setting | Adapted | ✅ | While iOS hides previews, the lock screen shows "A memory from 3 years ago. Unlock to see it." With previews always on, iOS shows the photo too |
| Receive shared photos | Share Extension | Adapted | ✅ | With Pro: choose or create an album. Without Pro: saves to Photos and does not mention Pro, because Apple rule 4.4 bans purchases and marketing inside extensions. MyRoll offers albums the next time it opens. The extension cannot open MyRoll afterwards. A Live Photo is saved without its moving part |
| MyRoll Pro, lifetime | StoreKit 2 one-time purchase | Same | ✅ | Real purchases need the Apple Developer account. The story shows Android's photos for albums, cleanup and memories. Favorites are free, so they are not in it |
| Restore purchase | Restore button | Same | ✅ | Required by Apple |
| Launch price with an end date | Scheduled price change | Adapted | ✗ | A lower price first, then the regular price |
| Test Pro switch | A separate Beta build | Adapted | ✅ | The phone test app is a Release build, so a Debug-only switch would leave Pro features untestable. An automatic check proves the App Store build has no switch |

---

## 9. Not possible on iOS: summary

| Feature | Why | Closest alternative |
|---|---|---|
| Rename the real file | The original file name is read-only | A title kept in MyRoll |
| Set as wallpaper | No function for apps | Share sheet, then Apple Photos |
| Skip delete confirmations | iOS always asks | One confirmation for a whole batch |
| Restore from the system's deleted items | Apps have no access | MyRoll Trash |
| Automatic emptying of Trash | Needs the user's approval | Reminder to empty it |
| Move a photo out of the main library | Albums are lists, not folders | Add to album; filter "not in an album" could be added later |

---

## 10. Do not copy

### Old Android code that is no longer used

- `FirstRunSplash.kt`, `WeeklyGalleryActivity.kt`, `StorageBreakdownCard.kt`, `MediaManagementSetupScreen.kt`
- `QuickGuide.kt`. The new onboarding marks it as seen (`A/MainActivity.kt:81`), so it does not appear.

### Android problems found while reading

These were found by reading, not by running the app. The Android app was not changed.

| Problem | iOS behaviour |
|---|---|
| A free user who shares photos into MyRoll loses that share when the Pro screen opens (`A/navigation/MyRollShell.kt:802`) | The Share Extension only saves the photos. The Pro page appears later, inside MyRoll, and the photos are kept until the user buys or cancels |
| Free users get memory notifications but cannot open Memories | Send free users only what they can open |
| "Every few days" mode always shows the same memory line (`A/data/notifications/DailyNotifications.kt`) | Rotate the lines properly |
| Review checks only the newest 300 items and does not say so | Say so, or let the user scan more |
| Replacing a motion photo loses its moving part | Keep it, or offer only Save a copy |
| The Pro page has no Terms or Privacy links | Add both |

---

## 11. State of the existing iOS app

**Working and worth keeping:** photo access, sorter, albums, tags, search, shared albums, MyRoll Trash, and a cloud build that produces an installable app. The last run on `main` passed on 2026-12-02.

**Needs work**

- Old colours, logo and Home.
- Fixed font sizes throughout, so Dynamic Type does not work.
- Large views that mix screen and logic. They need view models to be testable.
- Only 8 unit tests and 1 UI test. The UI test cannot fail the build today (`.github/workflows/ios.yml`).
- The build runs only for `main`, pull requests or a manual start, so work on `ios-initial-build` needs a manual start or a pull request.

---

## 12. Apple rules that shape the design

Full compliance work is Phase 3. These points affect the plan now.

| Topic | Effect on MyRoll |
|---|---|
| Xcode 26 is required for uploads now. **From April 2027 the iOS 27 SDK is required**, and apps must target iOS 15 or later | Build on GitHub's `xcode-27` machine with a fixed Xcode version. iOS 17 stays the minimum |
| Extensions (4.4) | No purchases or marketing in the Share Extension or widgets |
| Digital features must use In-App Purchase, with a way to restore (3.1.1) | StoreKit 2 and a Restore button |
| Login options (4.8) and account deletion (5.1.1) | Do not apply: MyRoll has no accounts |
| Tracking permission | Does not apply: no tracking |
| User content moderation | Does not apply: nothing is shared inside MyRoll |
| Privacy policy in the app and store listing (5.1.1) | Needs an iOS version; the current policy describes Android |
| No other platforms mentioned (2.3.10) | Reword Android text |
| Privacy manifest | Add reasons for each new API, and a manifest for each extension |
| Recording (2.5.14) | Clear recording indicator |

Sources:
- [Upcoming requirements](https://developer.apple.com/news/upcoming-requirements/)
- [Submitting apps, April 2027 rule](https://developer.apple.com/app-store/submitting/)
- [Cloud identifiers](https://developer.apple.com/documentation/photos/phcloudidentifier)
- [Keychain access and backups](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlocked)
- [Photo edits](https://developer.apple.com/documentation/photos/phcontenteditingoutput)
- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [App Store support: iOS usage](https://developer.apple.com/support/app-store/)
- [Required-reason APIs](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)
- [PhotoKit changes](https://developer.apple.com/documentation/photos/phphotolibrary)
- [Keeping a widget up to date](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)
- [Testing purchases with sandbox](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox)
- [GitHub macOS runner images](https://github.com/actions/runner-images)

---

## 13. Proposed build order

Each lettered part is built, tested and committed on its own on `ios-initial-build`. 📱 marks a stop for testing on a real iPhone.

1. **Foundation**
   - a. Build machine on Xcode 27, tests that can fail the build, Beta build with the Pro test switch
   - b. Data safety: cloud IDs, Trash entries kept when photos are missing, move-undo fix. Tests include a restored phone where no IDs match
   - c. New colours, logo, Dynamic Type, String Catalog
2. **Navigation and access:** a. tab bar; b. photo access, limited access, empty and error states. Turn off Apple's automatic "select more photos" prompt and offer our own button
3. **Sort:** a. gestures and Trash; b. undo; c. orders and file sizes; d. recap and stamps; e. video controls; f. Live Photos and details 📱
4. **Albums and tags:** a. new Albums design; b. Photos view; c. tag tools
5. **Main screens:** a. Home; b. Search; c. You; d. Settings
6. **Clean up and memories:** a. checks; b. old screenshots; c. memories
7. **Editors:** a. crop; b. adjust and filters; c. markup; d. saving; e. video 📱
8. **MyRoll Pro:** a. purchase and restore; b. gates and Pro page
9. **Locked** 📱
10. **System features:** a. App Group, then widgets; b. notifications; c. Share Extension 📱
11. **Camera:** a. photo; b. video; c. manual controls and look 📱
12. **Onboarding.** Last feature, because it teaches and sells the finished ones
13. **Compliance review and full test pass** 📱

### Decisions only the owner can make

| Decision | What it blocks |
|---|---|
| Pro price | App Store product setup, not the code |
| Apple Developer account | Real purchase tests in step 8, TestFlight and release |
| Pushing `ios-initial-build` | Every cloud build, because the push makes that code public |

### What cannot be proven without a real iPhone

Camera, Face ID, haptics, gesture feel, large libraries, iCloud-only photos, and real purchases. Sandbox purchases and TestFlight also need the paid Apple Developer Program. Whether App Groups work through Sideloadly with a free account must be tested in step 10.
