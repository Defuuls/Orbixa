# Security Policy

## Architectural Security Model

Orbixa is a **strictly read-only** cross-platform imageboard browser and media archiver. Its security architecture enforces:

- **HTTPS by Default**: All network requests require `https://` unless explicitly overridden in future developer tooling.
- **SSRF & Private-Network Blocking**: `PluginSecurityGuard` blocks `localhost`, loopback (`127.0.0.1`, `::1`), link-local (`169.254.0.0/16`), and RFC1918 private network ranges (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`), including DNS resolution checks to prevent DNS rebinding.
- **Plugin Isolation**: Plugins must declare `supportedDomains` and `PluginCapability` sets and route all traffic through `AppPluginHttpClient`.
- **Download Safety**: Filenames are sanitized against path traversal, payloads are size-capped, and executable/script magic bytes (ELF, PE/MZ, Mach-O, HTML) are rejected before saving.
- **Isolated Credentials**: Per-source credentials are stored encrypted at rest using Android Keystore (AES-GCM) and iOS Keychain, keyed by `sourceId`.

## Reporting a Vulnerability

If you discover a security vulnerability in Orbixa, please report it privately by opening a **GitHub Security Advisory** on `https://github.com/Defuuls/Orbixa/security/advisories` rather than filing a public issue.

Please include:
- A clear description of the vulnerability and affected component/file.
- Steps to reproduce or a minimal proof of concept.
- Potential impact assessment.
