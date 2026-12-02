# Setting up your own build

This is a personal build of [Cashew](https://github.com/jameskokoska/Cashew) (GPL-3.0). It differs from the original in three ways:

- **No paywall.** Every feature is available; the app never contacts the store.
- **Sync goes through your own Firebase project** (free Spark plan), with an email and password.
- **Sync is manual.** It runs only when you press **Sync now**. Nothing syncs on launch, after a change, or in the background.

GitHub builds the Android app for you. You need a GitHub account and a Google account, nothing installed on your computer.

Do the steps in this order. Steps 2 and 3 are needed once.

---

## 1. Put the code on GitHub

1. On GitHub, create a new repository (private is fine). Do not add a README or licence.
2. Upload this folder to it. From a computer with git:

   ```
   cd Cashew-main
   git init -b main
   git add -A
   git commit -m "Cashew personal build"
   git remote add origin https://github.com/YOUR-NAME/YOUR-REPO.git
   git push -u origin main
   ```

   Without git: install [GitHub Desktop](https://desktop.github.com), choose **Add local repository**, pick this folder, and publish it.

The first build starts on its own after the push. It will work, but **wait to install it until steps 2 and 3 are done**, so the app has sync and a permanent signing key.

## 2. Create your Firebase project (for sync)

1. Go to <https://console.firebase.google.com> and **Add project**. Google Analytics is not needed. The project stays on the free **Spark** plan; do not upgrade.
2. **Authentication** → Get started → **Sign-in method** → **Email/Password** → Enable → Save.
3. **Firestore Database** → Create database → pick the location nearest to you → **Start in production mode**.
4. In Firestore, open the **Rules** tab, replace everything with the contents of [`budget/firestore.rules`](budget/firestore.rules), and press **Publish**. These rules let each signed-in user reach only their own data.
5. **Project settings** (gear icon) → **Your apps** → Android icon. Enter the package name exactly:

   ```
   com.budget.tracker_app
   ```

   Register the app and **download `google-services.json`**. Skip the remaining steps of that wizard.
6. In your GitHub repository: **Settings → Secrets and variables → Actions → New repository secret**.
   - Name: `GOOGLE_SERVICES_JSON`
   - Value: open the downloaded `google-services.json` in a text editor, copy all of it, paste.

Without this secret the app still builds and works, but the Sync page says sync is not set up.

## 3. Add a signing key

Android only installs an update over an existing app if both are signed with the same key. Without your own key, every build gets a throwaway key, and you would have to uninstall the app (losing unsynced data) before each update.

Add four more repository secrets (same place as in step 2):

| Secret | Value |
| --- | --- |
| `KEYSTORE_BASE64` | your keystore file, base64 encoded (one long line) |
| `KEYSTORE_PASSWORD` | the keystore password |
| `KEY_ALIAS` | the key alias |
| `KEY_PASSWORD` | the key password |

If you were given a `signing` folder together with this code, it already contains a keystore and a `github-secrets.txt` with these four values ready to paste. The folder is deliberately not part of the repository.

To make your own key instead, on any computer with Java installed:

```
keytool -genkeypair -v -keystore cashew-release.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias cashew
base64 -w 0 cashew-release.jks > keystore-base64.txt      # macOS: base64 -i cashew-release.jks -o keystore-base64.txt
```

**Keep the keystore file and its password somewhere safe, and never commit them to the repository.** If you lose them you can never update the installed app again, only uninstall and reinstall. Anyone who has them can produce an app that installs as an update over yours.

## 4. Build and install

1. In your repository open **Actions → Build Android app → Run workflow**. A build takes roughly 10 to 20 minutes.
2. When it is green, open **Releases** and download the `.apk` on your phone.
3. Open the file to install. Android will ask you to allow installs from your browser or file manager.

Every later push to `main` builds a new release automatically.

> **If you already have Cashew from Google Play installed:** this build uses the same app ID but a different signing key, so Android will refuse to install it over the Play version. First export your data in the Play version (**Settings → Backups → Export Cashew Data File**), uninstall it, install this build, then **Import Cashew Data File**.

## 5. Sync

1. In the app: **More → Sync** (on tablets, the sync button in the sidebar).
2. First device: enter an email and a password and press **Create account**. Other devices: enter the same email and password and press **Login**.
3. Press **Sync now**.

Each press uploads this device's data and merges in what changed on your other devices. To move a change from phone A to phone B: **Sync now** on A, then **Sync now** on B.

Once you have created your account you can stop anyone else from registering in your project: Firebase console → Authentication → Settings → User actions → untick **Enable create (sign-up)**.

---

## How sync stores your data

- `users/{your user id}/devices/{device id}` holds the details of one device's latest upload.
- `users/{your user id}/devices/{device id}/chunks/…` holds that device's database, gzip-compressed and cut into pieces of at most 700 KB (a Firestore document is limited to 1 MiB).
- A sync costs about one read per device, plus one write per 700 KB of compressed data when this device has changes, plus one read per 700 KB for each other device that has changes. The Spark plan allows 50,000 reads and 20,000 writes per day and 1 GiB of storage, so normal use stays far below the limits.
- When two devices changed the same item, the most recent change wins. This is the merge logic of the original app, unchanged.

## What was removed or hidden

These depended on the original developer's Google and Firebase projects and cannot work in a build signed with your key:

- Google sign-in, Google Drive backups, and the Google Drive sync they powered
- Photo attachments (they were stored in Google Drive)
- Gmail transaction scanning and shared budgets (already off by default)
- In-app feedback to the developer

For backups, use **Settings → Backups → Export / Import Cashew Data File**, which saves the whole database to a file you control.

## Building on your own computer (optional)

```
cd budget
# put google-services.json in android/app/ and, to sign, key.properties in android/
flutter pub get
flutter build apk --release --no-tree-shake-icons
```

Use Flutter **3.19.6** and Java **17**; the project's Gradle setup does not build with newer Flutter releases. Web and iOS are not set up: to try them, fill in `budget/lib/firebase_options.dart` with the values from your Firebase project.

## Licence

Cashew is © James Kokoska and contributors, licensed under GPL-3.0 (see `LICENSE`). This modified version is distributed under the same licence. If you share the APK with anyone, you must also make this source code available to them. If Cashew is useful to you, consider supporting the original developer.
