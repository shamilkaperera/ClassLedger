# ClassLedger

A simple, fully offline iPhone app for tracking which tuition students have paid. SwiftUI, SwiftData, LocalAuthentication, CryptoKit and the iOS Keychain. No servers, accounts or outside packages. Requires iOS 17 or later.

## Two versions

- **Web app** (`web`): free, installed from a link, never expires. Published by GitHub Pages.
- **iPhone app** (`ClassLedger`): native, needs TestFlight, the App Store or a weekly cable install.

Backup files from one open in the other.

## Publishing the web app

Turn it on once under Settings > Pages > Source: **GitHub Actions**. After that, every change in `web` is tested and published by itself. When changing any file in `web`, also raise `VERSION` in `web/sw.js`, so phones pick up the new copy.

## Daily use

1. Create a batch with its class places, then add students.
2. When a student pays, tap the circle next to the name. The receipt code appears with Copy and Share buttons.
3. For the next month, open **Payments** and tap **Start new period**. Everyone becomes unpaid, and all earlier receipts are kept.

## Give it to someone with a link (TestFlight)

This needs the paid Apple Developer Program. Setup is done once:

1. In App Store Connect, create an app named ClassLedger with the bundle ID `com.shamilkaperera.classledger`. Register that ID first under Certificates, Identifiers & Profiles.
2. In App Store Connect, under Users and Access > Integrations, create an API key with the Admin role.
3. In this repository, under Settings > Secrets and variables > Actions, add `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY` (the full text of the `.p8` file) and `APPLE_TEAM_ID`. Never share these anywhere else.
4. In the Actions tab, run **Send to TestFlight**.
5. In App Store Connect > TestFlight, create an external group, add the build, and turn on the public link. Apple reviews the first build before the link works.

Each TestFlight build works for 90 days; run step 4 again before then. For a link that doesn't expire, submit the app to the App Store and request unlisted distribution.

## Install by cable from Windows (free)

1. In the **Actions** tab, open the newest green **Build ClassLedger** run, download **ClassLedger-ipa** and unzip it.
2. Install [Sideloadly](https://sideloadly.io), connect the iPhone by cable, drop in `ClassLedger.ipa`, and sign in with an Apple ID.
3. On the iPhone, turn on **Settings > Privacy & Security > Developer Mode**, then trust the Apple ID under **Settings > General > VPN & Device Management**.

**Apps signed with a free Apple ID stop opening after 7 days.** Install the same file again with the same Apple ID to renew it. Never delete the app first: that deletes the records.

## Try it on a Windows laptop

There is no iPhone simulator for Windows, but the same build run also makes **ClassLedger-simulator**. Download it from the run, then unzip it once to get `ClassLedger-simulator.zip`, and upload that zip to [appetize.io](https://appetize.io), which shows a working iPhone in the browser. Use made-up students only: that copy runs on someone else's server. The app on your own iPhone stays offline.

## Install from a Mac

Open `ClassLedger.xcodeproj` in Xcode 16 or later, choose your team under Signing & Capabilities, select your iPhone, and press Run.

## Good to know

- Nothing is ever marked paid automatically, and periods change only when you start a new one.
- A student can be paid once per period. Undoing a tick retires its code for good.
- Deleting a student keeps the receipts. A batch or place can be deleted only when it has no students.
- The app locks whenever you leave it, and after three minutes without a touch.
- After five wrong PINs there is a wait, from 30 seconds up to an hour.
- **A forgotten PIN can't be reset.** The only way back is to delete the app, install it again and restore a backup.
- Records are encrypted by iOS while the phone is locked, which needs a passcode on the iPhone. They are left out of iCloud backups.
- Backup files are encrypted with your password. They also appear in the Files app under On My iPhone > ClassLedger > Backups.
- Restoring a backup replaces everything in the app, after a confirmation and your PIN.

## Code layout

| Folder | Contents |
| --- | --- |
| `Core` | Receipt codes, search, validation, backup encryption |
| `Models` | SwiftData records, linked by UUID |
| `Services` | `Ledger` (every change) and backup |
| `Security` | Keychain, PIN, Face ID, lock window |
| `Features` | Screens |
| `ClassLedgerTests` | Automated tests |
| `ClassLedgerUITests` | A full walkthrough, with pictures on the `screens` branch |
