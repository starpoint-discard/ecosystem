# Starpoint Discard (rider app)

Claim, navigate and complete pickup jobs.
Part of Starpoint Discard, a smart waste disposal service operating in Ghana.

## This folder is self contained

It carries its own copy of the design system, artwork, fonts and Supabase
wiring under `lib/core/`, and depends on no sibling folder and no shared
package. You can copy this directory on its own and it will still build.

The generated files `lib/core/design/tokens.g.dart` and
`lib/core/design/assets.g.dart` are written by `tools/figma-sync` in the
parent repo. That tool is only needed when the Figma design changes; building
and releasing never touches it.

## Setup

```
cp env.example.json env.json    # then fill in your Supabase URL and publishable key
flutter pub get
```

`env.json` is gitignored. It holds no secret: the publishable key is safe to
ship, and every table is protected by row level security.

## Run

```
flutter run --dart-define-from-file=env.json
```

## Test

```
flutter test
```

## Build

```
flutter build apk    --release --dart-define-from-file=env.json   # Android APK
flutter build appbundle --release --dart-define-from-file=env.json   # Play Store
flutter build ipa    --release --dart-define-from-file=env.json   # App Store
```

Release signing is configured in `android/app/build.gradle.kts`. Until real
keys are added it signs with the debug key so `--release` runs locally.
