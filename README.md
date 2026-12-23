<p align="center">
  <img src="assets/icons/orbixa_compass_icon.png" alt="Orbixa" width="120" />
</p>

<h1 align="center">Orbixa</h1>

<p align="center">
  A minimal, read-only cross-platform imageboard browser and media archiver built with Flutter.
</p>

---

## Features

- **Browse & Reels:** Read-only board, catalog, thread, and vertical Reels media browsing across 4chan, 8kun, Endchan, Kohlchan, BBW-chan, 2chan, FoolFuuka archives, and custom HTTPS sources.
- **Offline & Resilience:** SQLite WAL-backed catalog/thread/attachment caching with staleness banners, pruned-thread recovery (saved snapshots, local cached copy, and FoolFuuka archive lookup), and honest partial-failure reporting for starred feeds.
- **Media & Archiving:** Cross-platform image/WebM/video playback (`libmpv`), local SQLite + FTS5 full-text search with configurable retention, immutable thread snapshots, and offline media downloads.
- **Privacy & Security:** Local-only storage with zero telemetry, HTTPS-only networking, DNS-over-HTTPS lookups (Cloudflare / Quad9 / Google) before DNS-pinned SSRF blocking with 60 s connection pooling, per-host rate limiting (`If-Modified-Since` / `304`), and an internal browser with ad/tracker blocking.

## Supported Platforms & Distribution

Current source version: **21.0 — Sapphire Nocturne**.

- **Android** — Install the signed APK from [GitHub Releases](https://github.com/Defuuls/Orbixa/releases). Each release includes `SHA256SUMS`.
- **iOS** — Install from TestFlight. Releases do not include an IPA.
- **Debian and Ubuntu** — Install the `.deb` from [GitHub Releases](https://github.com/Defuuls/Orbixa/releases) with `sudo apt install ./orbixa-<version>-<shade>.deb`. It is the same app, with a large desktop window, image decoding up to 5120 px, and saving a file into a folder you choose. Building from source still needs Flutter 3.50.3, GTK 3, and `libmpv-dev`.

Tag a release as `21.0` (no `v` prefix) only after `pubspec.yaml` is `21.0.0+2100` and `CHANGELOG.md` has a `## [21.0]` section. See [Contributing](CONTRIBUTING.md#cutting-a-release).

## Documentation & Wiki

- **Project Site & Wiki:** [Orbixa Documentation & Wiki](https://defuuls.github.io/Orbixa/wiki/index.html) (source in [docs/wiki/](docs/wiki/index.html))
- **Changelog:** [CHANGELOG.md](CHANGELOG.md)
- **Contributing:** [CONTRIBUTING.md](CONTRIBUTING.md)
- **Privacy & Security:** [PRIVACY.md](PRIVACY.md) · [SECURITY.md](SECURITY.md) · [LICENSE](LICENSE)

## Building from Source

Requires Flutter 3.50.3, Dart SDK 3.10+, and JDK 17 + Android SDK for Android builds.

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test packages integration_test
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
```

## Troubleshooting: A Source Won't Load

- **"Thread expired or pruned" (HTTP 404):** Imageboard threads expire quickly. Use the **Open Saved Snapshot**, **Open Cached Copy**, or **Search Archive** buttons directly on the thread error screen.
- **"Source is busy" (HTTP 429):** Orbixa enforces per-host rate limits (1 req/s on 4chan API hosts) and honors `Retry-After`. Wait a few seconds and tap **Retry**.
- **"Blocked by security guard":** Custom sources must use `https://` and resolve to public IP addresses (loopback and private LAN addresses are blocked).
- **Offline or flaky connection:** Previously viewed boards, catalogs, and threads fall back to SQLite cache with a staleness banner so you can keep reading offline.
- **Corporate proxy / VPN:** DNS-pinned sockets bypass system HTTP proxies by default. Enable **Settings → Network → Built-In HTTP / SOCKS5 Proxy** so API and download traffic use your proxy (DNS pinning is skipped on that path; treat the proxy as trusted). DoH still contacts hardcoded resolver IPs; the in-app WebView and video playback resolve outside Dart DoH after preflight.
