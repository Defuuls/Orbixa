import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';

/// Application-managed HTTP client backed by Dio.
///
/// Enforces HTTPS, SSRF/private-network blocking, redirect validation,
/// and per-plugin domain isolation.
class AppPluginHttpClient implements PluginHttpClient {
  AppPluginHttpClient({
    Dio? dio,
    PluginSecurityGuard securityGuard = const PluginSecurityGuard(),
    this.plugin,
    this.sourceBaseUrl,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 20),
                followRedirects: true,
                maxRedirects: 5,
                validateStatus: (status) => status != null && status < 600,
                headers: const {
                  'User-Agent': 'Orbixa/1.0 (Read-Only Imageboard Browser)',
                  'Accept': 'application/json, text/plain, */*',
                },
              ),
            ),
        _guard = securityGuard;

  final Dio _dio;
  final PluginSecurityGuard _guard;
  final Plugin? plugin;
  final String? sourceBaseUrl;

  @override
  Future<PluginHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) =>
      _request('GET', url, headers: headers);

  @override
  Future<PluginHttpResponse> head(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) =>
      _request('HEAD', url, headers: headers);

  Future<PluginHttpResponse> _request(
    String method,
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) async {
    if (plugin != null) {
      _guard.enforceDomainAccess(
        plugin: plugin!,
        targetUri: url,
        sourceBaseUrl: sourceBaseUrl,
      );
    } else {
      _guard.validateRemoteUri(url);
    }

    final response = await _dio.request<dynamic>(
      url.toString(),
      options: Options(
        method: method,
        headers: headers,
        responseType: ResponseType.plain,
      ),
    );

    final finalUri = response.realUri;
    _guard.validateRemoteUri(finalUri);

    final flatHeaders = <String, String>{};
    response.headers.forEach((key, values) {
      if (values.isNotEmpty) {
        flatHeaders[key.toLowerCase()] = values.join(', ');
      }
    });

    final rawData = response.data;
    final body = rawData is String ? rawData : jsonEncode(rawData ?? '');

    return PluginHttpResponse(
      statusCode: response.statusCode ?? 0,
      body: body,
      headers: flatHeaders,
      finalUrl: finalUri.toString(),
    );
  }
}
