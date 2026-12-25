# Answers for App Store Connect

Checked on Apple's pages on 2026-12-25. Sources are at the end.

## App information

| Field | Answer |
|---|---|
| Name | `texts/name.txt`. Apple shows only when you create the app whether the name is free |
| Subtitle | `texts/subtitle.txt` |
| Bundle ID | `com.myroll.gallery` |
| Main category | Photo & Video |
| Second category | Utilities |
| Language | English (U.S.) |
| License agreement | Apple's standard one |
| Copyright | `2026`, or the year you release, and your legal name. Apple adds © |
| Privacy policy address | `https://myroll.in/privacy-iphone`, once published |
| Support address | `https://myroll.in/support`, once published |
| Sign-in needed for review | No |

**Content rights:** answer **No** to third-party content. This is true only once every photo inside the app and in the screenshots is yours or licensed. Today no licence is on record for the four guide photos in `MyRoll/Resources/Guide/`, which also appear on the Pro page.

## App privacy

**"Do you or your third-party partners collect data from this app?" → No.** The page will say "Data Not Collected".

- Apple counts data as collected when it leaves the device and you or a partner can keep it. MyRoll processes everything on the iPhone.
- Apple's payment does not count: you never get the payment details.
- Help opens the user's own email app, so support emails are sent outside MyRoll.

If analytics, crash reporting or a server is ever added, change this answer first.

## Age rating

Answer **No** or **None** to every question. Expected result: **4+**.

| Question that could cause doubt | Answer | Why |
|---|---|---|
| Unrestricted web access | No | Links open outside MyRoll |
| User-generated content, social media, messaging | No | Nothing is published or sent to other users inside MyRoll |
| Shared location | No | Never used |
| Advertising | No | No ads |
| Parental controls, age assurance | No | MyRoll has neither |
| Made for Kids | No | Not a children's app |

## Export compliance

MyRoll uses encryption only through Apple's own system: file checks, and encrypting the Locked album.

- **Documents to upload: none.** Apple asks for none when encryption is limited to what is in its operating system. That includes the French form.
- `project.yml` already has `ITSAppUsesNonExemptEncryption: false`, so App Store Connect should not ask with each upload. Keep it so while no other encryption library is added.
- Apple notes that some apps with exempt encryption may owe the US government a yearly self-classification report. Whether MyRoll does is a legal question that Apple does not answer.

## MyRoll Pro

| Field | Answer |
|---|---|
| Type | Non-consumable |
| Product ID | `myroll_lifetime`, exactly. It can never be changed or reused |
| Reference name | MyRoll Pro |
| Display name, description | `texts/pro_display_name.txt`, `texts/pro_description.txt` |
| Review picture | `ui-store-pro-review.png` from the picture step |
| Family Sharing | Your choice. The test setup has it off |

The first purchase must be **sent for review together with version 1**, in the same submission.

## Only you can decide

1. **Price of Pro.**
2. **EU trader status.** Apple makes every developer answer, even without selling in the EU. Selling a purchase is one of the signs of being a trader. A trader's **address or P.O. box, phone and email are shown publicly** in the EU store. Not a trader: buyers are told that EU consumer rights don't apply. You can also leave the EU out at first and add it later. Apple can't decide this for you. Ask an adviser if unsure.
3. **Countries.**

Also know: an individual's **legal name is shown as the seller**. Apple's Small Business Program lowers its share to 15%, but you must apply for it.

## Rules behind the texts and pictures

| Rule | What we did |
|---|---|
| 2.3.2 Say what needs a purchase | PRO label on pictures, separate list in the description |
| 2.3.3 Show the app in use | Each picture shows a real screen |
| 2.3.7 No prices in metadata | None. `scripts/check_store_texts.py` checks |
| 2.3.9 Rights to all pictures, no real people's data | See `DEMO-PHOTOS.md` |
| 2.3.10 No other mobile platforms | None. The same script checks |
| 3.1.1 Restore | On the Pro page |
| 4.4 Name the extensions, no selling in them | Widgets and the share sheet are in the description |
| 4.10 No charging for the camera | Taking photos and videos is free |
| 5.1.1 Policy in the app and store | Both must open the iPhone policy |

## Sources

- [Screenshot sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- [Version fields](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/), [app fields](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/), [purchase fields](https://developer.apple.com/help/app-store-connect/reference/in-app-purchases-and-subscriptions/in-app-purchase-information/)
- [Sending a purchase for review](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase)
- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), last updated by Apple on 2026-10-16
- [App privacy](https://developer.apple.com/app-store/app-privacy-details/), [age ratings](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/)
- [Encryption documents](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/), [encryption key](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)
- [EU trader rules](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/)
- [Enrolling in Apple's app](https://developer.apple.com/help/account/membership/enrolling-in-the-app/), [Small Business Program](https://developer.apple.com/app-store/small-business-program/)
