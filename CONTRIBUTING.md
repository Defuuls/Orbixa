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

## Adding a New Imageboard Adapter

1. Create your adapter under `lib/plugins/built_in/` (or a declarative config in `lib/plugins/configuration/`) implementing `ImageboardAdapter` from `packages/imageboard_plugin_api`.
2. Register the adapter in `lib/app/providers.dart` (`pluginRegistryProvider`).
3. Add a contract test entry using `runImageboardAdapterContractTests` in `test/plugin_contracts_test.dart`.
4. Verify `flutter test` passes all contract tests.
