# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project status

This is a Flutter app scaffolded via `flutter create` and not yet customized — `lib/main.dart` still contains the default counter-app template, and `test/widget_test.dart` is the stock smoke test for it. There is no custom architecture yet: as real screens, state management, and services are added, expand this file with the patterns that emerge (navigation approach, state management choice, folder structure under `lib/`, etc.).

Platform targets are enabled for Android, iOS, Linux, macOS, Web, and Windows (all present under their respective top-level directories).

## Commands

```bash
# Install dependencies
flutter pub get

# Run the app (defaults to an attached/available device; use -d to target one)
flutter run
flutter devices          # list available targets
flutter run -d chrome    # run in a browser
flutter run -d macos     # run as a native macOS app

# Static analysis (lint rules come from package:flutter_lints, configured in analysis_options.yaml)
flutter analyze

# Run all tests
flutter test

# Run a single test file
flutter test test/widget_test.dart

# Run a single test by name
flutter test --plain-name "Counter increments smoke test"

# Format code
dart format .

# Build release artifacts
flutter build apk        # Android
flutter build ios        # iOS
flutter build web        # Web
flutter build macos       # macOS
```

Dart SDK constraint: `^3.12.2` (see `pubspec.yaml`). Flutter channel: `stable` (see `.metadata`).

## Notes

- `pubspec.yaml` is the single source of truth for dependencies, assets, and fonts — add packages there and run `flutter pub get` rather than editing `pubspec.lock` by hand.
- `.metadata` is managed by the Flutter tool (tracks the revision the project was created/migrated from) — don't hand-edit it.
