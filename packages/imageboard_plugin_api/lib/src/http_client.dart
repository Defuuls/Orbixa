/// Application-managed HTTP response passed to plugins.
class PluginHttpResponse {
  const PluginHttpResponse({
    required this.statusCode,
    required this.body,
    this.headers = const <String, String>{},
    this.finalUrl,
  });

  final int statusCode;
  final String body;
  final Map<String, String> headers;
  final String? finalUrl;
}

/// Application-managed networking interface.
///
/// Plugins must use this interface instead of opening raw sockets or HTTP
/// clients so Orbixa enforces HTTPS, private-network blocking, redirect
/// validation, and per-source credentials centrally.
abstract class PluginHttpClient {
  Future<PluginHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  });

  Future<PluginHttpResponse> head(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  });
}

/// Security exception raised when a plugin or URL violates Orbixa policy.
class PluginSecurityException implements Exception {
  const PluginSecurityException(this.message);
  final String message;

  @override
  String toString() => 'PluginSecurityException: $message';
}

/// Plugin runtime exception.
class PluginException implements Exception {
  const PluginException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() =>
      'PluginException($message${statusCode != null ? ', status: $statusCode' : ''})';
}
