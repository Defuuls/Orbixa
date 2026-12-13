import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';

/// Application-managed HTTP client backed by Dio.
///
/// Enforces HTTPS, DNS-rebinding/SSRF blocking, pre-flight redirect
/// validation on every hop, and per-plugin domain isolation.
class AppPluginHttpClient implements PluginHttpClient {
  AppPluginHttpClient({
    Dio? dio,
    PluginSecurityGuard securityGuard = const PluginSecurityGuard(),
    this.plugin,
    this.sourceBaseUrl,
    this.resolveDns = true,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 20),
               followRedirects: false,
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
  final bool resolveDns;
  static const int _maxRedirects = 5;

  @override
  Future<PluginHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) => _request('GET', url, headers: headers);

  @override
  Future<PluginHttpResponse> head(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) => _request('HEAD', url, headers: headers);

  Future<PluginHttpResponse> _request(
    String method,
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) async {
    var currentUri = url;
    late Response<dynamic> response;

    for (var hop = 0; hop <= _maxRedirects; hop++) {
      if (hop == 0 && plugin != null) {
        _guard.enforceDomainAccess(
          plugin: plugin!,
          targetUri: currentUri,
          sourceBaseUrl: sourceBaseUrl,
        );
      } else {
        _guard.validateRemoteUri(currentUri);
      }

      if (resolveDns) {
        await _guard.validateResolvedHost(currentUri);
      }

      response = await _dio.request<dynamic>(
        currentUri.toString(),
        options: Options(
          method: method,
          headers: headers,
          followRedirects: false,
          validateStatus: (status) => status != null && status < 600,
          responseType: ResponseType.plain,
        ),
      );

      final status = response.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = response.headers.value('location');
        if (location == null || location.isEmpty) break;
        if (hop == _maxRedirects) {
          throw const PluginSecurityException('Too many redirects.');
        }
        currentUri = currentUri.resolve(location);
        continue;
      }
      break;
    }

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
      finalUrl: currentUri.toString(),
    );
  }
}
