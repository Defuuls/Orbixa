# Changelog

All notable changes to **Orbixa** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.0] — Celestial Amber (`#F2C57C`) - 2026-12-12

### Added
- Signed iOS builds in the release workflow (manual `.p12` + App Store profile, or App Store Connect API cloud signing) with automatic TestFlight upload.

### Changed
- Releases are now major-only (`2.0`, `3.0`, …); point releases are no longer produced.
- The release workflow verifies the Android keystore up front and refuses to publish a debug-signed APK.

### Fixed
- Android release APK was never published: the keystore secret was corrupt, so the 1.01 build failed at signing. The upload keystore has been regenerated.

## [1.01] — Obsidian Plum (`#1A102B`) - 2026-12-12

### Added
- Production Android release signing via GitHub Actions keystore secrets and ProGuard minification.
- Support for `.01` point releases alongside `1.0`–`99.0` color-shade codenames.

## [1.0] — Obsidian Plum (`#1A102B`) - 2026-12-12

### Added
- Universal read-only data models (`packages/imageboard_models`) and plugin API (`packages/imageboard_plugin_api`).
- SQLite + FTS5 persistence (`packages/imageboard_database`), media inspector & bounded LRU disk cache (`packages/imageboard_media`), and plugin compatibility suite (`packages/imageboard_testing`).
- Built-in adapters for 4chan, Vichan/Tinyboard, Lynxchan, Futaba, Textboards, FoolFuuka archives, and declarative `ConfigDrivenAdapter`.
- Responsive Phone (7-tab) and Tablet (resizable 3-panel) UI with `ThreadReelsScreen` vertical reels browsing, `MediaViewerScreen`, `OrbixaVideoPlayer`, persistent `DownloadService`, and `ArchiveService`.
- Security & privacy hardening: `SECURITY.md`, `PRIVACY.md`, DNS-rebinding & executable payload protection, Android Keystore AES-256-GCM credential encryption, iOS backup exclusion, Incognito mode, and spoiler/NSFW masking.
