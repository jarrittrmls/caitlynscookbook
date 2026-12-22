# Share links: one-time setup

Share links look like `https://caitlyns-cookbook.web.app/r/k7Qm2xPa9fLw`.
On a phone with the app they open the recipe in the app. Phones only do that
after checking two files on the website, which say which app may open its
links. Those files are in `hosting/public/.well-known/` and need your ids.

## 1. Android: the signing key fingerprint

Print the debug key's SHA-256 (the key `flutter run` signs with):

```powershell
keytool -list -v -keystore "$env:USERPROFILE\.android\debug.keystore" -alias androiddebugkey -storepass android -keypass android
```

(If `keytool` isn't found: `cd android`, then `.\gradlew signingReport`.)

Copy the value after `SHA256:` (like `AB:CD:12:...`) into
`hosting/public/.well-known/assetlinks.json` in place of
`REPLACE_WITH_DEBUG_SHA256`. In phase 9 the release key's fingerprint (and
Google Play's, from the Play Console) is added to the same list.

## 2. iOS: Team ID and Associated Domains

1. Find your Team ID: developer.apple.com → Account → Membership details.
   Put it in `hosting/public/.well-known/apple-app-site-association` in place
   of `REPLACE_WITH_TEAM_ID` (it stays followed by `.com.youngers.caitlynscookbook`).
2. Open `ios/Runner.xcworkspace` in Xcode, select **Runner** → target
   **Runner** → **Signing & Capabilities**.
3. Click **+ Capability**, add **Associated Domains**, and under it add
   `applinks:caitlyns-cookbook.web.app`.
4. Xcode creates `ios/Runner/Runner.entitlements`; commit it.

## 3. Deploy

```powershell
flutter pub add share_plus
firebase deploy --only hosting,functions,firestore:rules,storage
```

Check the files are live: open
`https://caitlyns-cookbook.web.app/.well-known/assetlinks.json` and
`https://caitlyns-cookbook.web.app/.well-known/apple-app-site-association`
in a browser. Both should show the JSON with your ids.

## 4. Try it

Reinstall the app on each phone after deploying (phones check the files when
the app is installed). Then share a recipe, text the link to the other phone,
and tap it.

If Android opens the browser instead of the app:

```powershell
adb shell pm verify-app-links --re-verify com.youngers.caitlynscookbook
adb shell pm get-app-links com.youngers.caitlynscookbook
```

The second command should list `caitlyns-cookbook.web.app: verified`. If it
says `1024` or `legacy_failure`, the fingerprint in `assetlinks.json` doesn't
match the key the app was signed with.

On iOS, links typed into Safari's address bar open in Safari by design; tap
the link in Messages or Notes instead. A long-press on the link and
"Open in Caitlyn's Cookbook" also works.
