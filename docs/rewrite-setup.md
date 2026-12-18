# Rewrite setup (phase 1)

Run these once, in order, from the project folder on the `AI_Rewrite` branch.
Nothing here touches the real Firebase data.

## 1. Remove the old app code

The new code is already in `lib/`. The old screens, widgets, providers and
models are still there and won't compile against the new `pubspec.yaml`, so
remove them (they stay in git history):

```sh
git rm -r lib/screens lib/widgets lib/providers lib/models lib/data
```

Keep `lib/firebase_options.dart` and `lib/assets/`.

## 2. Regenerate the Android and iOS folders

The current `android/` folder uses a Gradle setup that recent Flutter versions
no longer build. Recreating both platform folders is the reliable fix. The app
ids stay the same (`com.example.meals_app` on Android, `com.example.mealsApp`
on iOS), so phones treat the new app as an update.

```sh
cp android/app/google-services.json ../google-services.json.bak
git rm -r android ios linux macos windows web
flutter create --org com.example --project-name meals_app --platforms android,ios .
cp ../google-services.json.bak android/app/google-services.json
```

`flutter create` doesn't overwrite files that already exist, so `lib/`,
`test/` and `pubspec.yaml` are left alone.

Then connect Firebase to the new folders (this also adds the Gradle plugin):

```sh
npm install -g firebase-tools        # if you don't have it
firebase login
dart pub global activate flutterfire_cli
flutterfire configure --project=caitlyns-cookbook --platforms=android,ios
```

If it asks to overwrite `lib/firebase_options.dart`, say yes.

Platform settings to check by hand:

- **Android** `android/app/build.gradle.kts`: `minSdk` at least `23`.
  `android/app/src/main/AndroidManifest.xml`: `android:label="Caitlyn's Cookbook"`.
- **iOS** `ios/Podfile`: `platform :ios, '15.0'` (uncomment the line).
  `ios/Runner/Info.plist`: `CFBundleDisplayName` = `Caitlyn's Cookbook`.
  In Xcode, set Runner's minimum deployment target to 15.0 as well.

App icon:

```sh
flutter pub get
dart run flutter_launcher_icons
```

## 3. Get packages, analyze, test

```sh
flutter pub get
flutter analyze
flutter test
```

If `pub get` says a version can't be resolved, run
`flutter pub upgrade --major-versions` and then the three commands again.

**Please send me the full output of `flutter analyze` and `flutter test`.**
The code was written without a Flutter SDK on hand, so expect a few fixes.

## 4. Run against the local emulators

```sh
firebase emulators:start
# in another terminal:
flutter run --dart-define=USE_EMULATOR=true
```

On a physical phone, add `--dart-define=EMULATOR_HOST=<your PC's IP>`.
The emulator UI is at http://localhost:4000. Create an account in the app;
it lives only in the emulator.

What you should see: sign in / create account / forgot password, then four
tabs (Plan, Recipes, Shopping, People) with "coming soon" screens, and Sign out
on the People tab.

## 5. Before phase 4 (photos)

Upgrade the Firebase project to the Blaze plan in the Firebase console and set
a budget alert (e.g. $5) in Google Cloud Billing. Cloud Storage stops working
on the free Spark plan.

**Do not deploy `firestore.rules` to the real project yet.** They are written
for the new data layout and are deployed at cutover (phase 9).
