## Summary

<!-- Describe what this PR changes and why. -->

## Checklist

- [ ] Preserves Orbixa's strictly **read-only** architecture (no posting/uploading/moderation)
- [ ] Passes `dart format --output=none --set-exit-if-changed lib test packages integration_test`
- [ ] Passes `flutter analyze --no-fatal-infos`
- [ ] Passes `flutter test`
- [ ] New imageboard/archive adapters include `runImageboardAdapterContractTests` coverage
- [ ] Remote URLs and redirects are validated via `PluginSecurityGuard`
