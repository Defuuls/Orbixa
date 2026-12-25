# Contributing to Orbixa

Thank you for your interest in contributing to **Orbixa**!

## Core Principles

1. **Strictly Read-Only**: Orbixa never implements posting, thread creation, moderation, or media uploading.
2. **Plugin-First Architecture**: Features in the UI, download manager, media viewer, and archive engine must remain independent of any single imageboard API.
3. **Security & Privacy First**: All remote requests must go through `AppPluginHttpClient` / `PluginSecurityGuard` (HTTPS, SSRF/private-network blocking, DNS rebinding checks).

## Local Development Setup

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

Ensure formatting matches Dart standards before opening a PR:

```bash
dart format lib test packages integration_test
```

Key screens are compared with saved screenshots. The comparison runs on Linux only. After an intended visual change, update the screenshots there and check them in the diff:

```bash
flutter test --update-goldens test/screenshots
```

GitHub also fails when the tests run fewer lines than `tool/check_coverage.dart` asks for. To check it locally:

```bash
flutter test --coverage && dart run tool/check_coverage.dart
```

### Icons

The app uses its own icon font and no stock icons, and a test checks that. To add or change an icon, edit the drawings in `tool/icons/glyphs.py`, then rebuild the font and `lib/app/orbixa_icons.dart`:

```bash
pip install -r tool/icons/requirements.txt
python3 tool/icons/build_font.py
```

`tool/icons/build_launcher.py` draws the launcher icon and writes every size of it.

## Adding a New Imageboard Adapter

1. Create your adapter under `lib/plugins/built_in/` (or a declarative config in `lib/plugins/configuration/`) implementing `ImageboardAdapter` from `packages/imageboard_plugin_api`.
2. Register the adapter in `lib/app/providers.dart` (`pluginRegistryProvider`).
3. Add a contract test entry using `runImageboardAdapterContractTests` in `test/plugin_contracts_test.dart`.
4. Verify `flutter test` passes all contract tests.

## Cutting a release

Versions are `major.minor`. `20.0` is major 20. `20.1` is a point release and keeps the Prismatic Pearl shade. The version code is `major * 100 + minor`.

1. Set `pubspec.yaml` to `major.minor.0+<version code>` (20.0 is `20.0.0+2000`, 20.1 is `20.1.0+2001`).
2. Set `kDefaultAppVersion` in `lib/features/onboarding/onboarding_controller.dart` to that same string.
3. Add a non-empty `## [20.1]` section to `CHANGELOG.md`. A point release keeps the major's shade.
4. Merge that change to `main`.
5. Tag the merge commit `20.1` and push the tag. Do not prefix it with `v`.
6. The release workflow runs tests first. Android, Debian, and iOS then build at the same time, each on its own runner. The APK and the `.deb` are separate files. iOS goes to TestFlight and is not packed into either file. The GitHub Release attaches whichever of the APK and `.deb` finished. `SHA256SUMS` lists only those files.
7. If the iOS job fails, or the `xcode-27` runner never starts it, Retry TestFlight re-runs the failed jobs automatically. It stops after three attempts. Cancelling the whole release does not restart it.

`workflow_dispatch` can build the same version without a new tag. Leave TestFlight enabled unless you are diagnosing a signing failure. Tags `16.0` and `18.0` have no GitHub Release assets because their Android jobs failed.
