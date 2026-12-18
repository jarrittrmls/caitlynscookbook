# Caitlyn's Cookbook

Plan meals, keep recipes and shop from one combined list, shared with your
household. Flutter (iOS and Android) on Firebase.

## Layout

- `lib/core/` theme, router, Firebase setup, units, ingredient parser, shared widgets
- `lib/features/<feature>/{domain,data,ui}/` auth, recipes, plan, shopping, household, people
- `firestore.rules`, `storage.rules`, `firebase.json` Firebase config and local emulators
- `docs/rewrite-setup.md` one-time setup for the rewrite

## Everyday commands

```sh
flutter analyze
flutter test
firebase emulators:start
flutter run --dart-define=USE_EMULATOR=true   # against the emulators
flutter run                                   # against the real project
```

App data is fetched on demand and refreshed by pulling down; the only live
listener is Firebase sign-in state.
