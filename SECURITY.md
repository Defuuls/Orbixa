# Security Policy

## Architectural Security Model

Orbixa is a **strictly read-only** cross-platform imageboard browser and media archiver. Its security architecture enforces:

- **HTTPS-Only Network Policy**: API adapters, downloads, and the built-in browser require `https://` URLs, aligning with Android's `cleartextTrafficPermitted="false"` network security config and iOS App Transport Security (ATS).
- **SSRF & Private-Network Blocking**: `PluginSecurityGuard` blocks `localhost`, loopback (`127.0.0.1`, `::1`, IPv4-mapped `::ffff:127.0.0.1`), link-local (`169.254.0.0/16`), multicast, and RFC1918 private network ranges (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`). `AppPluginHttpClient` resolves DNS, validates every returned IP, and pins direct socket connections to those validated IPs in a 60-second TTL connection pool with pre-flight revalidation on every redirect hop.
- **Encrypted DNS (DoH)**: Hostname lookups for API, image, download, and video preflight use DNS-over-HTTPS by default (Cloudflare `1.1.1.1`, with Quad9 / Google as options). Resolver IPs are hardcoded so the first query does not use plaintext system DNS. Answers still pass SSRF validation before DNS IP pinning. Settings can disable DoH or fall back to the OS resolver if DoH fails. DoH is not DoT; the in-app WebView and libmpv still use their own resolvers after Dart preflight.
- **Plugin Domain Isolation**: Dedicated adapters declare explicit `supportedDomains` (e.g. `4chan.org`, `4cdn.org`), while generic multi-instance adapters declare `source-host` to restrict API calls strictly to the registered source's host and subdomains. Static media downloads/thumbnails validate HTTPS + non-private IPs without tying CDNs to the API host.
- **Known Scope Boundaries**:
  - **Video playback (`media_kit` / `libmpv`)**: Orbixa performs pre-flight URI and DNS validation before opening a stream, after which `libmpv` opens the HTTPS stream directly (it does not route video bytes through a local Dart proxy).
  - **Direct Pinned Sockets**: DNS-pinned connections connect directly to validated origin IPs and do not currently tunnel through system HTTP proxies.
  - **User HTTP proxy**: When a custom proxy Dio client is configured, DNS pinning is skipped for that client; host-literal SSRF checks still apply. Treat a configured proxy as trusted.
  - **In-app WebView**: Navigation is HTTPS-only with host-literal private-network blocking. Subresource loads are not DNS-pinned; prefer the system browser for untrusted destinations when stronger isolation is required.
- **Download Safety**: Filenames are sanitized against path traversal, payloads are size-capped, and executable/script magic bytes (ELF, PE/MZ, Mach-O, HTML) are rejected before saving.
- **Isolated Credentials**: Per-source credentials are stored encrypted at rest using Android Keystore (AES-GCM) and iOS Keychain, keyed by `sourceId`.

## Reporting a Vulnerability

If you discover a security vulnerability in Orbixa, please report it privately by opening a **GitHub Security Advisory** on `https://github.com/Defuuls/Orbixa/security/advisories` rather than filing a public issue.

Please include:
- A clear description of the vulnerability and affected component/file.
- Steps to reproduce or a minimal proof of concept.
- Potential impact assessment.
