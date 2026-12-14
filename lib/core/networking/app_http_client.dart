import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';

/// Raw binary HTTP response returned by [AppPluginHttpClient.getBytes].
class AppBinaryHttpResponse {
  const AppBinaryHttpResponse({
    required this.statusCode,
    required this.bytes,
    this.headers = const <String, String>{},
    this.finalUrl,
  });

  final int statusCode;
  final Uint8List bytes;
  final Map<String, String> headers;
  final String? finalUrl;
}

/// Application-managed HTTP client backed by Dio.
///
/// Enforces HTTPS, DNS-rebinding/SSRF blocking with pinned socket IPs,
/// pre-flight redirect validation on every hop, response size caps, and
/// per-plugin domain isolation.
class AppPluginHttpClient implements PluginHttpClient {
  AppPluginHttpClient({
    Dio? dio,
    PluginSecurityGuard securityGuard = const PluginSecurityGuard(),
    this.plugin,
    this.sourceBaseUrl,
    this.resolveDns = true,
    this.maxResponseBytes = 25 * 1024 * 1024,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 20),
               followRedirects: false,
               validateStatus: (status) => status != null && status < 600,
               headers: const {
                 'User-Agent': 'Orbixa/4.0 (Read-Only Imageboard Browser)',
                 'Accept': 'application/json, text/plain, */*',
               },
             ),
           ),
       _customDio = dio != null,
       _guard = securityGuard;

  final Dio _dio;
  final bool _customDio;
  final PluginSecurityGuard _guard;
  final Plugin? plugin;
  final String? sourceBaseUrl;
  final bool resolveDns;
  final int maxResponseBytes;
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

  /// Fetches [url] as raw bytes using the same DNS-pinned multi-IP fallback,
  /// redirect validation, and [maxResponseBytes] streaming cap.
  Future<AppBinaryHttpResponse> getBytes(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) => _requestRaw('GET', url, headers: headers);

  Future<PluginHttpResponse> _request(
    String method,
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) async {
    final raw = await _requestRaw(method, url, headers: headers);
    return PluginHttpResponse(
      statusCode: raw.statusCode,
      body: utf8.decode(raw.bytes, allowMalformed: true),
      headers: raw.headers,
      finalUrl: raw.finalUrl,
    );
  }

  Future<AppBinaryHttpResponse> _requestRaw(
    String method,
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) async {
    var currentUri = url;
    late Response<ResponseBody> response;

    for (var hop = 0; hop <= _maxRedirects; hop++) {
      if (plugin != null) {
        _guard.enforceDomainAccess(
          plugin: plugin!,
          targetUri: currentUri,
          sourceBaseUrl: sourceBaseUrl,
        );
      } else {
        _guard.validateRemoteUri(currentUri);
      }

      List<InternetAddress>? pinned;
      if (resolveDns) {
        pinned = await _guard.validateResolvedHost(currentUri);
      }

      final client = _dioForHop(pinned);
      try {
        response = await client.request<ResponseBody>(
          currentUri.toString(),
          options: Options(
            method: method,
            headers: headers,
            followRedirects: false,
            validateStatus: (status) => status != null && status < 600,
            responseType: ResponseType.stream,
          ),
        );

        final status = response.statusCode ?? 0;
        if (status >= 300 && status < 400) {
          await response.data?.stream.drain<void>();
          if (!identical(client, _dio)) {
            client.close();
          }
          final location = response.headers.value('location');
          if (location == null || location.isEmpty) break;
          if (hop == _maxRedirects) {
            throw const PluginSecurityException('Too many redirects.');
          }
          currentUri = currentUri.resolve(location);
          continue;
        }

        final flatHeaders = <String, String>{};
        response.headers.forEach((key, values) {
          if (values.isNotEmpty) {
            flatHeaders[key.toLowerCase()] = values.join(', ');
          }
        });

        final contentLength = int.tryParse(flatHeaders['content-length'] ?? '');
        if (contentLength != null && contentLength > maxResponseBytes) {
          await response.data?.stream.drain<void>();
          throw const PluginSecurityException(
            'HTTP response exceeds maximum allowed size.',
          );
        }

        final builder = BytesBuilder(copy: false);
        final bodyStream = response.data?.stream;
        if (bodyStream != null) {
          await for (final chunk in bodyStream) {
            if (builder.length + chunk.length > maxResponseBytes) {
              throw const PluginSecurityException(
                'HTTP response exceeds maximum allowed size.',
              );
            }
            builder.add(chunk);
          }
        }

        return AppBinaryHttpResponse(
          statusCode: status,
          bytes: builder.takeBytes(),
          headers: flatHeaders,
          finalUrl: currentUri.toString(),
        );
      } finally {
        if (!identical(client, _dio)) {
          client.close();
        }
      }
    }

    throw const PluginSecurityException('HTTP request did not complete.');
  }

  Dio _dioForHop(List<InternetAddress>? pinned) {
    if (_customDio || pinned == null || pinned.isEmpty) {
      return _dio;
    }
    final addresses = List<InternetAddress>.unmodifiable(pinned);
    final hopDio = Dio(_dio.options);
    hopDio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final httpClient = HttpClient();
        httpClient.connectionFactory = (targetUri, proxyHost, proxyPort) async {
          final port = targetUri.hasPort
              ? targetUri.port
              : (targetUri.scheme == 'https' ? 443 : 80);
          final task = await _connectPinned(addresses, port);
          if (targetUri.scheme != 'https') {
            return task;
          }
          return ConnectionTask.fromSocket(
            task.socket.then(
              (socket) => SecureSocket.secure(socket, host: targetUri.host),
            ),
            task.cancel,
          );
        };
        return httpClient;
      },
    );
    return hopDio;
  }

  static Future<ConnectionTask<Socket>> _connectPinned(
    List<InternetAddress> addresses,
    int port,
  ) async {
    Object? lastError;
    for (final addr in addresses) {
      try {
        final socket = await Socket.connect(
          addr,
          port,
          timeout: const Duration(seconds: 6),
        );
        return ConnectionTask.fromSocket(
          Future<Socket>.value(socket),
          () => socket.destroy(),
        );
      } catch (e) {
        lastError = e;
      }
    }
    if (lastError != null) {
      Error.throwWithStackTrace(lastError, StackTrace.current);
    }
    throw const SocketException('No validated IP addresses available.');
  }
}
