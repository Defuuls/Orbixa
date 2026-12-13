# Privacy Policy

**Orbixa** is designed to keep your browsing, search index, downloads, and archives strictly on your device.

## Data Collection

- **No Telemetry or Analytics**: Orbixa does not include any analytics SDKs, crash-reporting trackers, or advertising frameworks.
- **No Central Servers**: Orbixa connects only to the imageboard and archive sources you explicitly select or register.

## Local Storage

- **SQLite Database (`orbixa.sqlite`)**: Stores registered sources, cached board metadata, FTS5 search indexes, favorites, browsing history, download queue state, and local archive snapshots on your device.
- **Disk Media Cache & Downloads**: Stored in your device's application directories.
- **Credentials**: Optional read-access credentials are stored encrypted on-device (Android Keystore / iOS Keychain) and isolated per `sourceId`.
- **Cloud Backups Disabled**: Android `allowBackup` is disabled and iOS local storage is excluded from iCloud backup.

## Your Controls

- **Incognito Mode**: Enable **Pause History (Incognito)** in **Settings** to browse without recording entries to `browsing_history` or `search_index`.
- **Wipe Local Data**: Clear browsing history, FTS5 search indexes, and disk media cache at any time from **Settings**.
