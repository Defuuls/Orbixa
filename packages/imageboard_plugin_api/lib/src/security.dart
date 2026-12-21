import 'dart:io';
import 'package:imageboard_models/imageboard_models.dart';
import 'http_client.dart';

/// Validates URLs and enforces plugin domain & capability isolation.
class PluginSecurityGuard {
  const PluginSecurityGuard();

  static final RegExp _ipv4Regex = RegExp(
    r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$',
  );

  /// Validates that [uri] is safe for external read-only requests:
  /// - Requires HTTPS by default (or HTTP only when explicitly allowed).
  /// - Blocks localhost, loopback, link-local, and RFC1918 private networks.
  Uri validateRemoteUri(Uri uri, {bool allowHttp = false}) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && !(allowHttp && scheme == 'http')) {
      throw PluginSecurityException(
        'Unsafe URL scheme "$scheme". HTTPS is required.',
      );
    }

    final host = uri.host.toLowerCase();
    if (host.isEmpty) {
      throw const PluginSecurityException('URL host must not be empty.');
    }

    if (_isPrivateOrLoopbackHost(host)) {
      throw PluginSecurityException(
        'Access to private or loopback host "$host" is blocked.',
      );
    }

    return uri;
  }

  /// Resolves [uri.host] and rejects empty results or any private/loopback IPs
  /// (DNS rebinding guard), returning the validated addresses.
  Future<List<InternetAddress>> validateResolvedHost(
    Uri uri, {
    Future<List<InternetAddress>> Function(String host)? lookup,
  }) async {
    validateRemoteUri(uri);
    final resolver = lookup ?? InternetAddress.lookup;
    final addresses = await resolver(uri.host);
    if (addresses.isEmpty) {
      throw PluginSecurityException(
        'DNS lookup returned no addresses for "${uri.host}".',
      );
    }
    for (final addr in addresses) {
      if (addr.isLoopback ||
          addr.isLinkLocal ||
          addr.isMulticast ||
          _isPrivateOrLoopbackHost(addr.address)) {
        throw PluginSecurityException(
          'Resolved IP "${addr.address}" for "${uri.host}" is in a blocked range.',
        );
      }
    }
    return addresses;
  }

  /// Sentinel value for generic multi-instance adapters declaring that network
  /// access is restricted strictly to the registered `sourceBaseUrl` host (and
  /// its subdomains) rather than arbitrary domains.
  static const String sourceHostScope = 'source-host';

  /// Ensures a plugin only accesses domains it declared (or the registered source host).
  void enforceDomainAccess({
    required Plugin plugin,
    required Uri targetUri,
    String? sourceBaseUrl,
  }) {
    validateRemoteUri(targetUri);
    final host = targetUri.host.toLowerCase();

    if (plugin.supportedDomains.contains('*')) {
      return;
    }

    final allowed = <String>{
      for (final d in plugin.supportedDomains)
        if (d.toLowerCase() != sourceHostScope) d.toLowerCase(),
    };
    if (sourceBaseUrl != null && sourceBaseUrl.isNotEmpty) {
      final parsed = Uri.tryParse(sourceBaseUrl);
      if (parsed != null && parsed.host.isNotEmpty) {
        allowed.add(parsed.host.toLowerCase());
      }
    }

    final matches = allowed.any(
      (domain) => host == domain || host.endsWith('.$domain'),
    );
    if (!matches) {
      throw PluginSecurityException(
        'Plugin "${plugin.id}" is not permitted to access "$host".',
      );
    }
  }

  /// Ensures a plugin declared [capability] before invoking it.
  void enforceCapability(Plugin plugin, PluginCapability capability) {
    if (!plugin.capabilities.contains(capability)) {
      throw PluginSecurityException(
        'Plugin "${plugin.id}" lacks required capability ${capability.name}.',
      );
    }
  }

  /// Sanitizes a remote filename to prevent path traversal or unsafe characters.
  String sanitizeFilename(String input, {String fallback = 'file'}) {
    final base = input.split(RegExp(r'[/\\]')).last.trim();
    final cleaned = base
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'\.{2,}'), '.');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return fallback;
    }
    return cleaned.length > 180 ? cleaned.substring(0, 180) : cleaned;
  }

  static bool _isPrivateOrLoopbackHost(String host) {
    var normalized = host.toLowerCase();
    if (normalized.startsWith('[') && normalized.endsWith(']')) {
      normalized = normalized.substring(1, normalized.length - 1);
    }
    final zoneIdx = normalized.indexOf('%');
    if (zoneIdx != -1) {
      normalized = normalized.substring(0, zoneIdx);
    }
    if (normalized == 'localhost' ||
        normalized.endsWith('.localhost') ||
        normalized.endsWith('.local')) {
      return true;
    }

    final parsed = InternetAddress.tryParse(normalized);
    if (parsed != null) {
      if (parsed.isLoopback || parsed.isLinkLocal || parsed.isMulticast) {
        return true;
      }
      final raw = parsed.rawAddress;
      if (parsed.type == InternetAddressType.IPv4 && raw.length == 4) {
        return _isBlockedIpv4Bytes(raw[0], raw[1], raw[2], raw[3]);
      }
      if (parsed.type == InternetAddressType.IPv6 && raw.length == 16) {
        final isAllZero = raw.every((b) => b == 0);
        if (isAllZero) return true;
        // ::ffff:0:0/96 (IPv4-mapped IPv6) or ::0:0/96 (IPv4-compatible IPv6)
        final isV4Mapped =
            raw.sublist(0, 10).every((b) => b == 0) &&
            ((raw[10] == 0xff && raw[11] == 0xff) ||
                (raw[10] == 0 && raw[11] == 0));
        if (isV4Mapped) {
          return _isBlockedIpv4Bytes(raw[12], raw[13], raw[14], raw[15]);
        }
        // fc00::/7 (Unique Local Addresses)
        if ((raw[0] & 0xfe) == 0xfc) return true;
        // fe80::/10 (Link-local)
        if (raw[0] == 0xfe && (raw[1] & 0xc0) == 0x80) return true;
        // ff00::/8 (Multicast)
        if (raw[0] == 0xff) return true;
      }
      return false;
    }

    final alternate = _tryParseAlternateIpv4(normalized);
    if (alternate != null) {
      return _isBlockedIpv4Bytes(
        alternate[0],
        alternate[1],
        alternate[2],
        alternate[3],
      );
    }

    final match = _ipv4Regex.firstMatch(normalized);
    if (match != null) {
      final a = int.tryParse(match.group(1)!) ?? -1;
      final b = int.tryParse(match.group(2)!) ?? -1;
      final c = int.tryParse(match.group(3)!) ?? -1;
      final d = int.tryParse(match.group(4)!) ?? -1;
      return _isBlockedIpv4Bytes(a, b, c, d);
    }
    return false;
  }

  /// Parses non-canonical IPv4 forms some stacks accept as loopback/private
  /// literals (decimal dword, octal/hex octets, and short dotted forms).
  static List<int>? _tryParseAlternateIpv4(String host) {
    if (host.isEmpty || host.contains(':')) return null;

    // Decimal / hex / octal dword form: 2130706433, 0x7f000001, 017700000001
    if (!host.contains('.')) {
      final dword = _parseIpv4Component(host, max: 0xffffffff);
      if (dword == null) return null;
      return [
        (dword >> 24) & 0xff,
        (dword >> 16) & 0xff,
        (dword >> 8) & 0xff,
        dword & 0xff,
      ];
    }

    final parts = host.split('.');
    if (parts.length < 2 || parts.length > 4) return null;
    final values = <int>[];
    for (final part in parts) {
      final parsed = _parseIpv4Component(part, max: 255);
      if (parsed == null) return null;
      values.add(parsed);
    }

    // Expand abbreviated forms the way many URL parsers do:
    // a.b -> a.0.0.b, a.b.c -> a.b.0.c
    while (values.length < 4) {
      values.insert(values.length - 1, 0);
    }
    return values;
  }

  static int? _parseIpv4Component(String raw, {required int max}) {
    if (raw.isEmpty) return null;
    final lower = raw.toLowerCase();
    int? value;
    if (lower.startsWith('0x')) {
      value = int.tryParse(lower.substring(2), radix: 16);
    } else if (lower.length > 1 && lower.startsWith('0') && _isOctal(lower)) {
      value = int.tryParse(lower, radix: 8);
    } else {
      value = int.tryParse(lower, radix: 10);
    }
    if (value == null || value < 0 || value > max) return null;
    return value;
  }

  static bool _isOctal(String value) {
    for (var i = 0; i < value.length; i++) {
      final c = value.codeUnitAt(i);
      if (c < 0x30 || c > 0x37) return false;
    }
    return true;
  }

  static bool _isBlockedIpv4Bytes(int a, int b, int c, int d) {
    if (a == 0 || a == 10 || a == 127) return true;
    if (a == 100 && b >= 64 && b <= 127) return true; // CGNAT 100.64.0.0/10
    if (a == 169 && b == 254) return true; // Link-local
    if (a == 172 && b >= 16 && b <= 31) return true; // RFC1918
    if (a == 192 && b == 168) return true; // RFC1918
    if (a >= 224) {
      return true; // Multicast & broadcast (224.0.0.0 - 255.255.255.255)
    }
    return false;
  }
}
