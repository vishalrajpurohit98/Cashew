# Setting up your own build

This is a personal build of [Cashew](https://github.com/jameskokoska/Cashew) (GPL-3.0). It differs from the original in three ways:

- **No paywall.** Every feature is available; the app never contacts the store.
- **Sync goes through your own Firebase project** (free Spark plan), with an email and password.
- **Sync is automatic** (on open, on return to the app and ~10 seconds after a change), and **Sync now** forces one. It can be turned off on the Sync page.

There are two independent parts. Do A to use the app; do B only if you want GitHub to build it for you.

---

## A. Use the app

### 1. Install

Each release under **Releases** has three APKs, one per phone chip type. Download one on your phone and open it. Android will ask you to allow installs from your browser or file manager.

- **`…-arm64.apk`**: almost every phone. Pick this one if unsure.
- **`…-arm32.apk`**: older or low-end phones. Use it if the arm64 one says "App not installed".
- **`…-x86_64.apk`**: emulators and a few tablets.

**Updates:** once a day the app checks Releases and offers the new APK for your phone ("Update available" → **Download** → open the file → **Update**). Your data stays. The popup lists what changed: GitHub Actions writes each release's "What's new" from the commit messages since the previous release (`.github/scripts/release_notes.py`). You can check by hand in **Settings → Data → Check for updates** or **More → About Kharcha**, and turn the daily check off in About. The popup only appears when a release newer than the installed app exists.

**Home screen widget:** long-press your home screen → **Widgets** → Kharcha → **Spent today**. It shows today's spending and this month's (counted like the Home summary card), and its **+** opens quick add. The numbers refresh whenever the app's data changes. After midnight the widget shows nothing spent yet today until the app is opened again.

> **If you have Cashew from Google Play installed:** Android will refuse to install this over it. First export your data there (**Settings → Backups → Export Cashew Data File**), uninstall it, install this build, then **Import Cashew Data File**.

The app is fully usable at this point. The rest is only for sync.

### 2. Turn on sync (once, about 5 minutes)

Open **More → Sync** in the app. It shows these same steps, with buttons that copy the text you need.

In a browser, at <https://console.firebase.google.com>:

1. **Add project.** Analytics is not needed. Stay on the free Spark plan.
2. **Build → Authentication → Get started → Email/Password → Enable → Save.**
3. **Build → Firestore Database → Create database → production mode.** Then open the **Rules** tab, replace everything with the rules from the app's **Copy rules** button (also in [`budget/firestore.rules`](budget/firestore.rules)), and press **Publish**.
4. **Project settings (gear) → Your apps → Android.** Package name `com.budget.tracker_app`. Register, and download **`google-services.json`**.

Back in the app:

5. Press **Choose google-services.json** and pick the file. Then press **Create account** with an email and password.

On every other device: install the app, choose the same `google-services.json`, and **Login** with the same email and password.

### 3. Sync

Sync runs by itself: when the app opens, when you come back to it, and about 10 seconds after a change. **Sync now** (More → Sync, or the button at the top of Home) forces one. That button shows a dot whenever this device has changes that haven't been synced yet, for example while you're offline.

If a change couldn't sync (or automatic sync is off):
- **Android:** pressing Back to leave the app with unsynced changes asks whether to sync first. If you leave the app another way (Home button, switching apps), a notification reminds you; tapping it opens the sync page.
- **Web:** closing or reloading the tab with unsynced changes shows the browser's "Leave site?" warning. It uploads this device's data and merges in what changed on your other devices. To move a change from phone A to phone B: **Sync now** on A, then on B.

Optional, once your account exists: stop anyone else registering in your project at Firebase console → Authentication → Settings → User actions → untick **Enable create (sign-up)**.

### 4. Credit cards

Make a card its own account: **More → Accounts → +**, name it, and switch on **Credit card**. Then set:

- **Credit limit**
- **Bill date:** the day of the month the bill is generated (1 to 31; in shorter months the last day is used)
- **Buffer days:** how many days after the bill date the payment is due
- **Owed now:** for a card you already use, the amount you owe today

Add purchases as normal expenses on the card account. A purchase belongs to the bill generated on or after its date, so one made on the bill date itself is on that day's bill. Purchases still count in your spending and budgets on the day you made them.

The card's bill shows at the top of **More → Scheduled** and on the card's account page: the amount due and its due date (red once overdue), what is not billed yet, the total owed and the available limit.

**Pay bill** records a payment:

- **From my account:** the money moves from that account to the card, as a transfer, so it is not counted as spending twice.
- **Paid by someone else:** the card is cleared without any of your accounts changing, and it is not counted as income. Switch on **I owe them this money** to also add it under **Loans → Long Term** as borrowed from that person; record repaying them there. Payments by the same person are added to the same loan.

Paying the bill restores the available limit by that amount, and paying everything owed brings it back to the full limit. Payments and refunds go against the latest bill first.

All your devices need this version before syncing, because card settings are new data.

### 5. AI assistant (type or speak to add expenses)

**Set up once:** get a free API key at <https://console.groq.com/keys> (Groq). In the app open **More → AI Assistant**, tap the settings icon, choose **Groq**, paste the key and press **Connect and load models**. The app fetches Groq's current models and picks one; you can choose another from the list. Google Gemini and OpenRouter work the same way, and **Other** accepts any OpenAI-compatible service.

**Typing:** write things like "Spent 300 at Zomato", "Zomato 500", "kal petrol 1200", "uber 150 and chai 20" or "got salary 50000". Each payment appears as a card showing the amount, category, account and date. Nothing is saved until you press **Add**; **Edit** opens the full form filled in, **Cancel** drops it, and **Undo** removes something you just added.

**Speaking:** press the microphone and say the same thing, in English or Hinglish. The app reads the entry back ("Add ₹300 for Zomato under Dining? Say yes or no") and listens: say "yes", "haan", "theek hai" to add, or "no", "nahi", "cancel" to skip. You can always tap the buttons instead. Voice language and the spoken confirmation can be changed in the assistant's settings.

**Asking about your money:** ask things like "Show my monthly analysis", "What was my biggest spend?", "How much did I spend on food this month?" or "Zomato pe kitna gaya?". The answer card shows the total, a few insights (compared with the period before, top category, biggest spend, most frequent payee), a breakdown, and the matching payments; tap a payment to open it. A broad word like "food" covers every matching category and subcategory. The AI only works out the question; the totals are calculated on your phone, and your transactions are never sent to the AI.

**When it isn't sure:** if a payment could fit more than one category (Blinkit: Groceries or Dining?), the card shows those categories as buttons, plus **Other…** for the full list. By voice, it asks which one. You can also tap the category or account on any card to change it before adding.

**Shortcut:** the ✨ button next to + (on Home, Transactions and Budgets) opens the assistant (long-press it to start listening straight away). You can also add the **Add by Voice** widget to your home screen (long-press the home screen → Widgets → Cashew), or long-press the app icon and choose **Add by voice**. Either opens the assistant already listening.

Entries go to the account selected on Home unless you name one ("Zomato 300 on HDFC card"). Once a payee has been added under a category, the same payee goes there again next time.

Your key stays on the phone and is not synced. What you type or say, and your category and account names, are sent to the AI provider you choose; your past transactions and balances are not.

---

### 6. Everyday shortcuts

- **Quick add:** tap **+** for a short form: type the amount, tap one of your most-used categories (or **More**), optionally a title, then **Add expense**. **More details** opens the full page with what you entered. A snackbar offers **Undo** for a few seconds. To have + open the full page instead, turn off **Settings → Quick add with +**.
- **This month card (top of Home):** shows what you've spent this month. Tap the ring to set a monthly limit; it then shows what's left and about how much a day. Under it: each credit card's bill, and subscriptions or upcoming payments due in the next 3 days, with **Pay**. Turn it off or move it under **Edit Home**.
- **Speaking to the assistant:** it keeps listening until you've finished: it stops about 4 seconds after you stop talking, or when you tap **Stop** (up to a minute). On some phones you may hear the start beep again during a long pause; that's the phone restarting its recogniser, and your words are kept.
- **Contrast:** **Settings → Contrast** (Standard, Medium, High) makes grey text darker, cards and dividers more visible, and the red/green amounts stronger.
- **Page headers:** pages use a compact top bar. For the old tall headers, choose **Settings → More options → Header height → Tall**.
- **Sync button:** shows **Synced 2h ago**; it turns orange if you haven't synced for a day.
- **Search:** under the search bar, tap **This month**, **Last 7 days**, **Expenses**, **Income**, **Over 1,000** or an account. Tap again to turn one off.
- **Undo:** deleting transactions, or saving an edit, shows a snackbar with **Undo**.
- **Add again today:** long-press a transaction, then in the menu choose **Add again today**.
- **Credit card page:** the card shows what's available, then the current bill (with a due countdown) and the next bill so far, side by side.
- Transactions show which account they're from when you have more than one, and the phone gives a short buzz on save and delete (turn off under **Settings → Vibrate on save and delete**).

### 7. New in this update

- **Look:** category icons use Google Material symbols in soft coloured circles (switch back under **Settings → Icon style → Classic**). On Android 12+ the app takes its colours from your wallpaper (turn off under **Settings → Material You**). Amounts are bolder and account tags softer; pages slide and fade more smoothly.
- **Home card:** tap **Today / Week / Month / Year** (or swipe) to change the period. The coloured strip splits spending by category; tap a colour or name to see those payments.
- **Transactions:** each day's total stays pinned at the top while you scroll that day.
- **Amount pad:** use ÷ × − + to add up, e.g. 250 + 80.
- **Ask AI:** long-press a transaction → ⋮ → **Ask AI**, pick a question or type your own.
- **Card limit warning:** a notification when a credit card passes 80%, 90% and 100% of its limit (in the browser, a message in the app).
- **Auto-capture payments (Android):** **Settings → Auto-capture payments**. Turn on **Bank SMS** (allow SMS access) and/or **UPI app notifications** (turn on "Kharcha payment capture" in the list that opens). Payments from Kotak, HDFC, SBI, ICICI, Axis and other bank SMS, and from Google Pay, PhonePe, Paytm, BHIM, CRED and bank apps, appear on the Home card as "payments found" for you to add or dismiss. Nothing is sent anywhere. If Android says it's a *restricted setting*, open Android Settings → Apps → Kharcha → ⋮ → **Allow restricted settings** first.

  **You're asked about each payment as it happens** (switch: **Ask me right away**, on by default):
  - App open: a "Payment detected" popup with the suggested title, category and account. **Add** saves it; **Ignore** drops it.
  - App closed or in the background: a notification such as "₹450 payment detected · From PhonePe" with **Review** (opens it in Kharcha) and **Ignore**. This needs notifications allowed for Kharcha.
  - Bank SMS are caught the moment they arrive. This uses the "receive SMS" permission, which Android grants along with SMS access. The same SMS read later from the inbox isn't offered twice.
  - OTPs and offers that only mention an amount don't raise alerts.
  - **Add from the notification:** when the app is closed, the alert reads the payment with the app's own rules, for example "₹450 paid to Zomato · Food? Tap Add to save it". **Add** saves it with that category without opening Kharcha, then shows "Added" with **Undo** for a minute. **Review** opens it, and **Ignore** drops it. Add appears only when a category could be suggested. This runs in a short background task (`lib/struct/paymentCapture/backgroundCapture.dart`). Until the new version has been opened once, the simpler alert with Review and Ignore is used.
  - **Trusted payees:** after you add payments to the same payee with the same category twice in a row, their next payments are added automatically. You get "Added ₹450 · Zomato, Food · trusted payee" with **Undo**. Undo, or adding with a different category, starts the count again. Manage them in **Auto-capture payments → Trusted payees**: one switch per payee and one for the whole feature.
- **Auto-category rules:** **Settings → Auto-category rules** (the app's saved titles): "Zomato" → Dining. They're used for captured payments, quick add (typing a title picks the category) and the AI. When adding a captured payment you can tick "Always use … for …" to save a rule.
- **Split with friends:** **Settings → Bill Splitter** splits a bill; each person's share is tracked under **Loans**. Open a loan where someone owes you and tap the chat icon to **remind them on WhatsApp** (optionally with your UPI ID).
- **Tax saver:** **Settings → Tax saver** shows how much of each limit you've used this tax year: Section 123 (was 80C, ₹1.5 lakh), Section 124 (was 80CCD(1B), NPS ₹50,000) and Section 126 (was 80D, health insurance). Choose which categories count, or add #80C / #80D / #NPS to a transaction's note. These deductions only apply under the old tax regime.
- **Mutual funds:** **Settings → Mutual funds**: search a fund, enter units and amount invested (and monthly SIP). The phone app updates prices (NAV) from AMFI via mfapi.in; in the browser, prices can't load, so type the NAV when editing a fund. **Log SIP** adds an instalment at the current price.
- **Bills from SMS:** with bank SMS turned on in Auto-capture, Kharcha reads bill messages such as "credit card bill ₹12,340, min due ₹620, due 15 Dec", electricity (BESCOM, Tata Power, MSEDCL…), phone and broadband (Airtel, Jio, Vi, ACT…), gas, insurance premiums and EMIs. They're listed under **Settings → Bills**, and the next few appear on Home as **Bills due** (move or hide it in **Edit Home**). A reminder comes at 9 am 3 days before and on the due date (switch: **Bill reminders**). A bill is marked paid when a payment of the same amount (or the minimum due) is captured, or when a "payment received" SMS arrives; you can also mark it paid, not paid, or remove it from its menu. **Look for bills in recent SMS** reads the last 60 days.
- **Refunds and cashback:** a refund SMS ("refund of ₹499 from Amazon credited…") is matched to the original payment from the same merchant. **Apply refund** lowers that payment's amount and adds a note such as "Refunded ₹499 on 6 Dec (was ₹1,299)", so your spending goes down and the refund isn't counted as income. If no match is found, or you prefer, **Add as income**. Refunds are never added automatically by trusted payees; the notification offers **Apply**. Cashback works the same way: apply it to the purchase from that merchant, or add it as income.
- **Ask in plain words:** in Search, type a question such as "how much on Zomato since Diwali?" or "kitna kharch hua petrol pe is mahine?" and press Enter (or tap **Ask**). The answer appears above the matching transactions. This uses your AI assistant (set it up first) and never adds transactions.
- **PDF report:** **Settings → PDF report** (or the link at the bottom of a monthly summary). Choose a month or a financial year: totals, spending by category and over time, tax-saver progress, the biggest expenses and, optionally, every transaction. **Save PDF** or **Share** (in the browser, **Download PDF**).
- **Hinglish:** **Settings → Language → Hinglish**. Menus, buttons and messages from the original app (about 940 texts) are in Hinglish, as are the main Kharcha screens (Home card, Settings, Bills, PDF report). Some newer Kharcha screens, such as Auto-capture details and the AI chat's own buttons, are still in English. The AI assistant and monthly summary reply in Hinglish too; change that under **AI Assistant → AI settings → Reply language** (Same as the app / English / Hinglish). Category names you already have aren't renamed.

## B. Build it on GitHub (optional)

GitHub builds a new APK every time the code changes. Nothing about Firebase goes on GitHub.

1. **Put the code in a repository.** Create an empty repository on GitHub (private is fine), then either:
   - install [GitHub Desktop](https://desktop.github.com), choose **Add local repository**, pick this folder, and publish it; or
   - with git:

     ```
     cd Cashew-main
     git init -b main && git add -A && git commit -m "Cashew personal build"
     git remote add origin https://github.com/YOUR-NAME/YOUR-REPO.git
     git push -u origin main
     ```

2. **Add one secret.** In the repository: **Settings → Secrets and variables → Actions → New repository secret**. Name it `SIGNING_KEY` and paste the single line from `SIGNING_KEY.txt` (it came with this code, separately from the repository).

3. **Get the app.** The build starts on its own after a push; you can also start it from **Actions → Build Android app → Run workflow**. After roughly 10 to 20 minutes the three APKs are under **Releases**.

### Web version

The same repository also publishes a web version of the app with GitHub Pages.

1. One-time: in the repository open **Settings → Pages** and set **Source** to **GitHub Actions**. On GitHub's free plan this needs the repository to be public.
2. Run **Actions → Deploy web app → Run workflow** (it also runs on every push).
3. Open `https://YOUR-NAME.github.io/YOUR-REPO/`.

The web version keeps its own copy of the data in that browser. Connect it to Firebase exactly like the phone: **More → Sync → Choose google-services.json**, log in with the same email and password, and press **Sync now**. The page itself is public, but it holds no data until someone logs in, and clearing the browser's site data erases the copy stored there, so sync before you do that.

### Why the signing key matters

Android only installs an update over an existing app if both are signed with the same key. `SIGNING_KEY` holds the key the provided APK was signed with, so GitHub builds install over it and over each other. Without the secret a build gets a throwaway key, cannot update an installed app, and is not published under Releases.

**Keep `SIGNING_KEY.txt` private and backed up, and never commit it.** If you lose it you can never update the installed app again, only uninstall and reinstall. Anyone who has it can produce an app that installs as an update over yours.

To use a key of your own instead (needs Java):

```
keytool -genkeypair -v -keystore keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias cashew
printf 'storeFile=keystore.jks\nstorePassword=YOUR-PASSWORD\nkeyAlias=cashew\nkeyPassword=YOUR-PASSWORD\n' > key.properties
tar -czf - keystore.jks key.properties | base64 -w 0 > SIGNING_KEY.txt     # macOS: base64 without -w 0
```

---

## Reference

### How sync stores your data

- `users/{your user id}/devices/{device id}` holds the details of one device's latest upload.
- `users/{your user id}/devices/{device id}/chunks/…` holds that device's database, gzip-compressed and cut into pieces of at most 700 KB (a Firestore document is limited to 1 MiB).
- A sync costs about one read per device, plus one write per 700 KB of compressed data when this device has changes, plus one read per 700 KB for each other device that has changes. The Spark plan allows 50,000 reads and 20,000 writes per day and 1 GiB of storage, so normal use stays far below the limits.
- When two devices changed the same item, the most recent change wins. This is the merge logic of the original app, unchanged.
- The app remembers which Firebase project to use on the device. **More → Sync → Disconnect from this project** forgets it without deleting anything.

### Monthly summary

On the 1st at about 9 am, a notification says last month's summary is ready, and Home shows "November in review" for the first week (✕ hides it until next month). The summary page (also in **Settings → Money tools → Monthly summary**, with arrows for earlier months) shows spending, the change against the month before, what you kept, and where it went. If the AI assistant is set up, it writes the summary from those figures (only the totals are sent, never your transactions). Otherwise a plain summary is used. It's written once per month and kept; ↻ writes it again. Turn it off at the bottom of that page.

### Privacy of AI keys

Your Groq, Gemini or OpenRouter key is stored only on the device, outside the app's settings. It is never in the synced database, in backup files or in exports. As a safety net, any setting whose name looks like a secret (API key, token, password, secret) is also left out of backups (`settingsJsonForBackup` in `lib/struct/settings.dart`), and `test/ai_keys_local_test.dart` checks both. On a new phone, enter the key again in the AI settings.

### What was removed or hidden

These depended on the original developer's Google and Firebase projects and cannot work in a build signed with your key:

- Google sign-in, Google Drive backups, and the Google Drive sync they powered
- Photo attachments (they were stored in Google Drive)
- Gmail transaction scanning and shared budgets
- In-app feedback to the developer, including "Suggest an icon"

The cleanup update deleted this code outright, together with the `google_sign_in`, `googleapis` and `in_app_review` packages, the old changelog, Cashew's leftover template test and about 240 unused texts in every language. The few pieces Firebase sync uses were moved to `lib/struct/syncLogs.dart`, and the database-recovery popup to `lib/widgets/databaseRecovery.dart`.

A later pass removed what nothing could reach any more: the "Pro" stand-ins (every feature is simply on), six unused widget files and about twenty unused helper functions.

Texts live in `budget/assets/translations/translations.csv`. After editing it, run `python3 generate-translations.py` in that folder to rebuild `generated/*.json`. The script used to download the original developer's Google Sheet; it now only reads the local file.

The declutter update also removed:

- The Pro page, store purchases and every paywall (all features are simply on)
- Feedback, FAQ, the changelog popup and the "rate the app" popup
- Email-template transaction scanning and the old notification scanner. **Auto-capture payments** replaces them, and text shared into the app ("Share → Kharcha") now opens as a detected payment for review.
- The **All Spending** page (the Transactions tab and the Home summary card cover it)
- The Bill splitter shortcut on the More tab (it is in **Settings → Money tools**)

And reorganised what was left:

- Settings is grouped into **Look**, **Preferences**, **Money tools** and **Data**.
- **App colours** is a single row: it uses your wallpaper colours or a colour you pick, and the "Colourful backgrounds" switch is inside it.
- Font and animation settings moved to **More Options → Motion and font**. The activity log is under **More Options → Transactions**.
- Home starts with a lighter set of sections: the summary card, pinned budgets, upcoming/overdue and the transaction list. The account switcher, account list, spending graph, pie chart and heat map are hidden, not removed: turn any of them back on in **Settings → Edit Home Page**.

The simplify update after that:

- **One + button.** Tap it to add; hold it to talk to the AI assistant. The quick-add sheet and the full add page both have an AI button too.
- **More** is down to six tiles. **Recurring** holds repeating payments (subscriptions and repetitive) and scheduled ones on two tabs. **Goals & loans** holds both on two tabs. Budgets is only in the bottom bar.
- **Transaction types** show as **One-time / Recurring / Loan**. Recurring saves as a subscription. Loan becomes Lent for an expense and Borrowed for income. Existing Upcoming and Repetitive items keep their type. **More Options → Transactions → Show all transaction types** brings back the full list.
- **Titles** is now **Auto-category rules**. It was already the same list.
- **Home:** Upcoming and Overdue are one slim row that disappears when nothing is due. The overall monthly budget is no longer pinned, because the summary card shows the same total. Its amount became the card's monthly limit if you hadn't set one. You can re-pin it from the budget's page.
- **₹ only:** new accounts are in rupees, and currency pickers and exchange rates are hidden. **More Options → Accounts → Several currencies** brings them back. This switch turned itself on if any of your accounts used another currency.
- **Automatic sync:** the app syncs when it opens, when it comes back from the background, and about 10 seconds after a change. You only see a message when changes arrive from another device. If it can't sync (offline), the sync dot and reminder still appear. You can turn it off on the Sync page.

Home and investments:

- **AI is on Home:** there's an AI button at the top of Home and an "Ask AI" bar under the summary card. Its mic starts voice input straight away. You can switch the bar off in Edit Home.
- **Optional Home cards** (Settings → Edit Home Page): **Investments** (value and gain), **Tax saver** (progress toward each limit for this tax year) and **Bill splitter** (Split a bill button, and what people owe you).
- **Investments** (was Mutual funds) also tracks **stocks**. Type an NSE symbol (RELIANCE, TCS), add .BO for BSE, or .US for US shares. Prices come from Yahoo Finance's public chart service and update when you open the page or the Home card. On the website they can't load (the service blocks browsers), so you type the price by hand there. US share prices are in dollars but are added to the total as rupees.

For backups, use **Settings → Data → Export / Import Kharcha Data File**, which saves the whole database to a file you control.

### Building on your own computer

```
cd budget
flutter pub get
flutter build apk --release --no-tree-shake-icons --split-per-abi --dart-define=KHARCHA_BUILT_AT=$(date +%s)
```

This makes one APK per chip type in `build/app/outputs/flutter-apk/` (`app-arm64-v8a-release.apk` is the one most phones need). `KHARCHA_BUILT_AT` lets the update check compare your build with the releases. GitHub Actions passes `KHARCHA_BUILD` (its build number) instead.

Icons come from a trimmed copy of `material_symbols_icons` in `budget/third_party/` that has only the Rounded font, which keeps every APK about 7 MB smaller. Use `Symbols.name_rounded` icons; `test/icon_style_test.dart` fails on any other style, because it would show as an empty box.

Split APKs get version code `chip × 1000 + build` (arm64 = 2416), which is higher than an APK for every phone (416). So once you have installed a split APK, keep using split APKs: an all-phones APK would count as a downgrade.

Use Flutter **3.19.6** and Java **17**; the project's Gradle setup does not build with newer Flutter releases. To sign, put `keystore.jks` in `android/app/` and `key.properties` in `android/`. If you would rather build your Firebase project into the app than connect it in the app, put `google-services.json` in `android/app/`. Web and iOS are not set up: to try them, fill in `budget/lib/firebase_options.dart`.

### Licence

Cashew is © James Kokoska and contributors, licensed under GPL-3.0 (see `LICENSE`). This modified version is distributed under the same licence. If you share the APK with anyone, you must also make this source code available to them. If Cashew is useful to you, consider supporting the original developer.
