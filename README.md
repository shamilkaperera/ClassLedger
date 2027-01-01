# ClassLedger

Offline tuition management for iPhone. SwiftUI, SwiftData, CryptoKit, LocalAuthentication and the iOS Keychain. No servers, accounts or outside packages. Requires iOS 17 or later.

## Daily use

1. Create a batch once, with its monthly fee.
2. Add students to it.
3. Each month, open **Payments** and tap each student who has paid. That is all. The reference code is created for you.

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

## Rules the app enforces

- One full payment per student per month, at the batch's monthly fee. Undo a wrong tick straight away, or reverse it later with a reason.
- Changing a fee never alters past payments.
- Payments are never edited or deleted. A reference is never reused, even after a reversal.
- Student IDs (`CL-0001`) are never reused.
- Transfers keep history. A late payment counts toward the class the student was in during that month.
- A student owes nothing for months before joining or while archived. In the month of archiving, nothing is owed.
- Every change is saved completely or not at all, and is written to the activity log.

## Security

- PIN and password are stored only as salted PBKDF2 hashes in the Keychain, on this device only.
- After five wrong tries there is a wait, growing from 30 seconds to an hour. Restarting the app or changing the clock does not skip it.
- The database uses complete file protection, so iOS keeps it encrypted while the phone is locked. This needs a passcode on the iPhone. It is excluded from iCloud backups.
- Backups use AES-256-GCM with a key derived from your password. Any damaged or altered file is refused.
- **A forgotten PIN can't be reset.** The only way back in is to delete the app, install it again and restore a backup.
- CSV files are not encrypted. Treat them as private.

## Backups

Backups appear in the Files app under On My iPhone > ClassLedger > Backups, and can be copied to Windows by cable through Apple Devices or iTunes file sharing. Keep a copy off the phone.

## Code layout

| Folder | Contents |
| --- | --- |
| `Core` | Periods, money, references, search, CSV, backup encryption |
| `Models` | SwiftData records, linked by UUID |
| `Services` | `Ledger` (every change), reports, backup and restore |
| `Security` | Keychain, PIN rules, Face ID, lock window |
| `Features` | Screens |
| `ClassLedgerUITests` | A full walkthrough of the app, with pictures on the `screens` branch |
| `ClassLedgerTests` | 34 automated tests |

`scripts/check_offline.sh` fails the build if network or logging code is ever added.

## Check on your iPhone in Airplane Mode

1. Set a PIN, lock, and unlock with Face ID and with the PIN.
2. Create a batch with two places, register a student, and transfer them.
3. Tick the student as paid, undo it, and tick again.
4. Open the receipt, reverse the payment, and check the activity log.
5. Create a backup, then restore it. It should report nothing to restore.
6. Leave the app with a sheet open. The app switcher should show only the cover.
