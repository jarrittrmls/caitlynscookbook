# Releasing Caitlyn's Cookbook

Both stores, start to finish. Do the sections in order; each says where it
happens (PC, Mac, a console). App ids: `com.youngers.caitlynscookbook` on
both platforms.

## 1. Code and server (PC)

```powershell
flutter pub add package_info_plus
dart run flutter_launcher_icons
flutter analyze
flutter test
cd functions; npm test; cd ..
firebase deploy --only hosting,functions,firestore:rules,storage
```

Check these open in a browser:

- https://caitlyns-cookbook.web.app/privacy.html
- https://caitlyns-cookbook.web.app/delete-account.html

## 2. Register the new Android app in Firebase

The Android package changed from `com.example.meals_app` (Google Play
doesn't accept `com.example`).

1. Firebase console → Project settings → Your apps → Add app → Android.
2. Package name `com.youngers.caitlynscookbook`. Skip the download and SDK steps.
3. Send Claude the App ID it shows (`1:401296040037:android:…`) to put in
   `lib/firebase_options.dart`.
4. Uninstall the old app from the Android phone; the new package installs as
   a separate app.

## 3. Android upload key (PC, once, keep it forever)

Google Play needs every update signed with the same key. Lose it and you'd
have to ask Google to reset it.

```powershell
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkey -v `
  -keystore "$env:USERPROFILE\caitlynscookbook-upload.jks" `
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Create `android/key.properties` (it's in `.gitignore`; never commit it):

```properties
storePassword=<the password you chose>
keyPassword=<the same password>
keyAlias=upload
storeFile=C:\\Users\\jarri\\caitlynscookbook-upload.jks
```

Back up the `.jks` file and the password somewhere safe outside the project
(a password manager can hold both).

Print its fingerprint and add it to `hosting/public/.well-known/assetlinks.json`,
in the `sha256_cert_fingerprints` list next to the debug one:

```powershell
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -list -v `
  -keystore "$env:USERPROFILE\caitlynscookbook-upload.jks" -alias upload
```

## 4. Google Play

1. Create a developer account at play.google.com/console ($25, once). It
   asks for identity verification, which can take a few days.
2. **New personal accounts must run a closed test before going public:** at
   least 12 testers opted in for 14 days in a row. Plan for that two weeks.
3. Create the app: name *Caitlyn's Cookbook*, app, free.
4. Build the bundle and upload it to a closed testing track:
   ```powershell
   flutter build appbundle
   ```
   The file is `build\app\outputs\bundle\release\app-release.aab`.
5. After the first upload: Test and release → App integrity → App signing.
   Copy the **App signing key certificate** SHA-256 and add it to
   `assetlinks.json` too (Play re-signs the app with its own key, so links
   need both). Redeploy hosting.
6. Fill in the app content forms (answers in section 6).
7. When the 14 days are up, apply for production access and promote the build.

## 5. App Store

1. App Store Connect → the app → App Information: category **Food & Drink**,
   privacy policy URL `https://caitlyns-cookbook.web.app/privacy.html`.
2. The app currently also runs on iPad, which means App Store needs iPad
   screenshots too. To ship iPhone-only: Xcode → Runner target → General →
   Supported Destinations → remove iPad.
3. Version page: screenshots (6.9" iPhone, 1320 × 2868; take them in the
   largest iPhone simulator with Cmd-S), description, keywords, support URL
   (the privacy page works), and the build from TestFlight.
4. **App Review information:** a demo account Apple can sign in with. Make
   one (for example `appreview@…`) with a few recipes, a planned week and a
   shopping list, and put its email and password here.
5. App Privacy and Age Rating: answers in section 6.
6. Submit for review. It usually takes a day or two.

## 6. Answers for the store forms

**Data collected** (Apple *App Privacy*, Google *Data safety*):

| Data | Collected | Linked to the person | Purpose | Shared with third parties |
| --- | --- | --- | --- | --- |
| Name | Yes | Yes | App functionality | No |
| Email address | Yes | Yes | App functionality (account) | No |
| Photos | Yes | Yes | App functionality | No |
| Other user content (recipes, plans, lists) | Yes | Yes | App functionality | No |

- Tracking / advertising: none. Analytics: none.
- Data encrypted in transit: yes. People can request deletion: yes, in the
  app and at https://caitlyns-cookbook.web.app/delete-account.html.
- Google *App access*: give the same demo account as Apple.
- Age rating questionnaires: answer "none" throughout (4+ / Everyone). Google
  *Target audience*: 13 and over.

**Listing text**

- Name: Caitlyn's Cookbook
- Subtitle (Apple, 30 characters): Recipes, meal plans & lists
- Short description (Google, 80 characters): Keep your recipes, plan the
  week's meals and shop from one list together.
- Keywords (Apple): recipes,meal planner,grocery list,shopping list,cookbook,
  meal plan,recipe box,family
- Description:

  > Keep every recipe in one place, plan the week's meals, and shop from one
  > list together.
  >
  > Recipes: import a recipe from almost any website with its photo, or type
  > your own. Ingredients scale with the servings and switch between US and
  > metric. Cook mode keeps the screen on, steps big, and timers one tap away.
  >
  > Meal plan: breakfast, lunch, dinner and snacks for the week. Drag meals
  > between days, add notes like "leftovers", and copy last week in one tap.
  >
  > Shopping list: add the week's meals and the ingredients are combined
  > ("2 lb chicken" plus "1 lb chicken" becomes 3 lb) and sorted by aisle.
  > Staples you always have are left off.
  >
  > Household: invite the people you cook with. Everyone sees the same
  > recipes, plan and list.
  >
  > Share a recipe with anyone by text or email; they can save it to their
  > own cookbook in one tap.
  >
  > No ads. No tracking.

## 7. After release

Set the store links in Firestore so older versions can be asked to update:
Firebase console → Firestore → collection `config`, document `app`:

| Field | Type | Value |
| --- | --- | --- |
| `minBuild` | number | `0` (raise it to the build number after `+` in `pubspec.yaml` to force older builds to update) |
| `iosUrl` | string | `https://apps.apple.com/app/id<the Apple ID in App Store Connect → App Information>` |
| `androidUrl` | string | `https://play.google.com/store/apps/details?id=com.youngers.caitlynscookbook` |
| `message` | string | optional; replaces the default "Time to update" text |

## 8. Cleanup

- Once the old link-only recipes are imported, delete
  `tools/migrate/service-account.json` and, in the Google Cloud console
  (IAM → Service accounts), delete that key.
- The old app's collections (`meals`, `categories`, `scheduledMeals`,
  `ingredients`) are kept as a backup for now; a small script can remove them
  later.
