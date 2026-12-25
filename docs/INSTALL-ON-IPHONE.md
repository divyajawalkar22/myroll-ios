# Install MyRoll on your iPhone for free (Windows + Sideloadly)

No Mac or paid Apple account needed. With a free Apple ID the app **expires after 7 days**; just repeat steps 3–5 to reinstall.

The app is named **MyRoll Beta** on the phone. It replaces an earlier MyRoll test install and keeps its tags and Trash.

## One-time setup
1. On Windows, install **iTunes** and **iCloud** from apple.com (the website versions, *not* the Microsoft Store versions). Sideloadly needs their iPhone drivers.
2. Install **Sideloadly** from https://sideloadly.io.
3. Use a **spare Apple ID** for signing (create a free one if needed), not your main account.

## Each install
1. Open https://github.com/divyajawalkar22/myroll-ios/actions, click the latest green run, and download **MyRoll-unsigned-ipa** at the bottom. Unzip it to get `MyRoll-unsigned.ipa`.
2. Connect the iPhone by USB, unlock it, and tap **Trust** if asked.
3. Open Sideloadly, drag in `MyRoll-unsigned.ipa`, enter the spare Apple ID, and click **Start**.
4. On the iPhone: **Settings › General › VPN & Device Management** → tap your Apple ID → **Trust**.
5. On iOS 16+: **Settings › Privacy & Security › Developer Mode** → on, then restart the phone and confirm.

Open MyRoll. Try it with a few unimportant photos first.

## Widgets and sharing into MyRoll
The app now contains two small extra parts: the widgets, and MyRoll in the share sheet. In Sideloadly, don't choose the option that removes app extensions.

Open MyRoll once, wait a few seconds and close it before adding a widget. If a widget keeps saying "Open MyRoll to start", the free signing left out the shared storage (App Group) that the parts need. The app itself still works normally.

## Limits of the free method
- A free Apple ID can register only a limited number of app parts each week. MyRoll uses 3 of them.
- The app stops opening after 7 days (reinstall to renew).
- A free Apple ID can have at most 3 sideloaded apps at a time.
- For TestFlight (no cable, no expiry) and the App Store, you need the paid Apple Developer account ($99/year).
