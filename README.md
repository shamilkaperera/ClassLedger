# ClassLedger

Offline tuition management for iPhone. SwiftUI, SwiftData, CryptoKit, LocalAuthentication and the iOS Keychain. No servers, accounts or outside packages. Requires iOS 17 or later.

## Install from Windows

iOS apps can only be compiled on a Mac, so GitHub's Mac computers do that step. The internet is used only to build and install; the app itself never connects.

1. Create a repository on github.com and upload everything in this folder, including `.github`.
2. Open the **Actions** tab and wait for **Build ClassLedger**. It should turn green.
3. Open the finished run and download **ClassLedger-ipa**. Unzip it to get `ClassLedger.ipa`.
4. Install [Sideloadly](https://sideloadly.io) on Windows, connect the iPhone by cable, drop in the `.ipa`, and sign in with your Apple ID.
5. On the iPhone, turn on **Settings > Privacy & Security > Developer Mode**, then trust your Apple ID under **Settings > General > VPN & Device Management**.

If it is red, the logs are attached to the run as `logs`.

**Apps signed with a free Apple ID stop opening after 7 days.** Install the same `.ipa` again with the same Apple ID to renew it. Do not delete the app first: that deletes the records. A paid Apple Developer account extends this to a year.

## Try it on a Windows laptop

There is no iPhone simulator for Windows, but the same build run also makes **ClassLedger-simulator**. Download it, unzip it once to get `ClassLedger-simulator.zip`, and upload that zip to [appetize.io](https://appetize.io), which shows a working iPhone in the browser. Use made-up students only: that copy runs on someone else's server. The app on your own iPhone stays offline.

## Install from a Mac

Open `ClassLedger.xcodeproj` in Xcode 16 or later, choose your team under Signing & Capabilities, select your iPhone, and press Run.

## Rules the app enforces

- One active payment per student per month. To correct one, reverse it with a reason and record it again. Part payments are not supported.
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
| `ClassLedgerTests` | 33 automated tests |

`scripts/check_offline.sh` fails the build if network or logging code is ever added.

## Check on your iPhone in Airplane Mode

1. Set a PIN, lock, and unlock with Face ID and with the PIN.
2. Create a batch with two places, register a student, and transfer them.
3. Record a payment, copy the reference, then try to pay the same month again. It should be refused.
4. Reverse the payment and check the activity log.
5. Create a backup, then restore it. It should report nothing to restore.
6. Leave the app with a sheet open. The app switcher should show only the cover.
