# Remont — renovation expense tracker (Mac + iPhone, SwiftUI)

The app UI is in Ukrainian. In-app labels below are quoted as they appear in the app, with an English translation in parentheses.

## Build and run on Mac
1. Unpack the archive and open `Remont.xcodeproj` in Xcode (16 or newer).
2. In the sidebar select the **Remont** project → **Remont** target → **Signing & Capabilities** tab:
   - **Team**: your Apple ID (Personal Team). If it is not in the list: Xcode → Settings → Accounts → "+".
   - If Xcode says the Bundle Identifier is taken, replace `com.anton.remonttracker` with your own, e.g. `com.<your-name>.remont`.
3. In the device list at the top select **My Mac** and press ▶︎ (⌘R).
4. To put the app in Applications: Product → Archive → Distribute App → Custom → Copy App, then drag Remont.app to /Applications.
   (Or simpler: after ⌘R, in Xcode choose Product → Show Build Folder in Finder → Products/Debug/Remont.app → copy it to Applications.)

## Install on iPhone
1. Connect the iPhone with a cable, enable Developer Mode on it (Settings → Privacy & Security → Developer Mode) and restart it.
2. In Xcode select your iPhone in the device list and press ▶︎.
3. The first time, on the iPhone: Settings → General → VPN & Device Management → trust your Apple ID.
4. With a free account the signature is valid for 7 days: once a week connect the phone and press ▶︎ in Xcode again. Your data is not lost when you do this.

## Mac ↔ iPhone sync
Data is stored in a single JSON file. To make both devices see the same data:
1. On Mac: «Налаштування» (Settings) → «Створити файл даних в iCloud Drive…» (Create data file in iCloud Drive…) → save it, e.g., as iCloud Drive/Ремонт.json.
2. On iPhone: «Налаштування» (Settings) → «Відкрити наявний файл даних…» (Open existing data file…) → pick the same file in iCloud Drive.

iCloud syncs the file on its own; the app merges changes record by record, so edits from both devices are not lost.
(A paid developer account is not required for this.)

## NBU exchange rates
The rate is taken from the National Bank of Ukraine API (bank.gov.ua) for the purchase date: the app first checks whether it is already stored; if not, it downloads and stores it.
If there is no internet connection or NBU has not published the rate yet, the nearest earlier rate is used, and the expense is recalculated automatically as soon as the exact rate becomes available (on launch, when returning to the app, or via «Налаштування» → «Оновити курси й перерахувати витрати» (Settings → Update rates and recalculate expenses)).
