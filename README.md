<p align="center">
  <img src="assets/icons/orbixa_compass_icon.png" alt="Orbixa Golden Celestial Compass Logo" width="140" />
</p>

<h1 align="center">Orbixa</h1>

<p align="center">
  <strong>Chart every board. Preserve every thread. Your celestial compass across the imageboard universe.</strong>
</p>

---

**Orbixa** is a lightweight, modular, strictly read-only cross-platform imageboard browser and media archiver built with **Flutter** and **Dart** for Android, iOS, and desktop.

## Core Architecture

- **Universal Data Model (`packages/imageboard_models`)**: Source-agnostic entities (`ImageboardSource`, `Board`, `Thread`, `Post`, `Attachment`, `MediaFile`, `Archive`, `ArchiveSnapshot`, `Download`, `Favorite`, `BrowsingHistory`, `Plugin`, `VerificationResult`).
- **Plugin System (`packages/imageboard_plugin_api`, `lib/plugins/`)**:
  - Built-in adapters: `FourChanAdapter`, `VichanAdapter` (Tinyboard), `LynxchanAdapter`, `FutabaAdapter`, `TextboardAdapter`, and `FoolFuukaArchiveAdapter`.
  - Declarative `ConfigDrivenAdapter` for custom JSON APIs without executing arbitrary code.
  - Central `PluginSecurityGuard` enforcing HTTPS, private/loopback SSRF blocking, per-plugin domain isolation, and filename sanitization.
- **SQLite + FTS5 Persistence (`packages/imageboard_database`)**: 14-table schema with full-text post search (`search_index`), SHA-256 media deduplication, persistent download queue, and immutable thread snapshots.
- **Media & Download Services (`packages/imageboard_media`, `lib/services/`)**: Magic-byte file signature inspection, bounded LRU disk cache, HTTP `Range` resume validation, cross-platform `media_kit` (`libmpv`) video/WebM playback, and external/local archiving.
- **Discovery (`lib/features/discovery/`)**: Built-in directory (`4chan`, `8kun`, `Endchan`, `Kohlchan`, `BBW-chan`, `2chan / Futaba`), one-tap `imageboards.net` sync, and manual HTTPS source probing.
- **Responsive UI (`lib/app/`, `lib/features/`)**: Phone 4-tab navigation (`Browse`, `Reels`, `Media`, `Settings`) and resizable Tablet three-panel layout with Riverpod state management and GoRouter navigation.