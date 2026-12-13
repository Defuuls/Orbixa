# Changelog

All notable changes to **Orbixa** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
