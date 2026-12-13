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

  /// Resolves [uri.host] and rejects any private/loopback IPs (DNS rebinding guard).
  Future<void> validateResolvedHost(
    Uri uri, {
    Future<List<InternetAddress>> Function(String host)? lookup,
  }) async {
    validateRemoteUri(uri);
    final resolver = lookup ?? InternetAddress.lookup;
    final addresses = await resolver(uri.host);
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
  }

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
      ...plugin.supportedDomains.map((d) => d.toLowerCase()),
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
    if (normalized.startsWith('::ffff:')) {
      normalized = normalized.substring(7);
    }
    if (normalized == 'localhost' ||
        normalized.endsWith('.localhost') ||
        normalized.endsWith('.local') ||
        normalized == '::1' ||
        normalized.startsWith('fc') ||
        normalized.startsWith('fd') ||
        normalized.startsWith('fe80:')) {
      return true;
    }

    final match = _ipv4Regex.firstMatch(normalized);
    if (match != null) {
      final a = int.tryParse(match.group(1)!) ?? -1;
      final b = int.tryParse(match.group(2)!) ?? -1;
      if (a == 10 || a == 127 || a == 0) return true;
      if (a == 169 && b == 254) return true;
      if (a == 172 && b >= 16 && b <= 31) return true;
      if (a == 192 && b == 168) return true;
      if (a == 100 && b >= 64 && b <= 127) return true;
    }
    return false;
  }
}
