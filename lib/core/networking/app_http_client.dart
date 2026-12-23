import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'http_coordinator.dart';

/// Injectable socket connector used for DNS-pinned multi-address fallback.
typedef PinnedSocketConnector =
    Future<Socket> Function(
      InternetAddress address,
      int port, {
      required Duration timeout,
    });

/// Injectable factory that builds a pinned [Dio] client for validated [addresses].
typedef PinnedDioBuilder =
    Dio Function(BaseOptions options, List<InternetAddress> addresses);

/// Raw binary HTTP response returned by [AppPluginHttpClient.getBytes].
class AppBinaryHttpResponse {
  const AppBinaryHttpResponse({
    required this.statusCode,
    required this.bytes,
    this.headers = const <String, String>{},
    this.finalUrl,
    this.fromNotModifiedCache = false,
  });

  final int statusCode;
  final Uint8List bytes;
  final Map<String, String> headers;
  final String? finalUrl;
  final bool fromNotModifiedCache;
}

/// Application-managed HTTP client backed by Dio.
///
/// Enforces HTTPS, DNS-rebinding/SSRF blocking with 60 s pooled pinned socket
/// IPs, pre-flight redirect validation on every hop, per-host rate limiting,
/// `If-Modified-Since`/`ETag` conditional caching, response size caps, and
/// per-plugin domain isolation.
class AppPluginHttpClient implements PluginHttpClient {
  AppPluginHttpClient({
    Dio? dio,
    PluginSecurityGuard securityGuard = const PluginSecurityGuard(),
    OrbixaHttpCoordinator? coordinator,
    PinnedDioBuilder? pinnedDioBuilder,
    this.plugin,
    this.sourceBaseUrl,
    this.resolveDns = true,
    this.maxResponseBytes = 25 * 1024 * 1024,
    this.enableConditionalCache = true,
    this.isBackground = false,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 20),
               followRedirects: false,
               validateStatus: (status) => status != null && status < 600,
               headers: const {
                 'User-Agent': kOrbixaUserAgent,
                 'Accept': 'application/json, text/plain, */*',
               },
             ),
           ),
       _customDio = dio != null,
       _guard = securityGuard,
       _coordinator =
           coordinator ??
           (dio == null
               ? OrbixaHttpCoordinator.shared
               : OrbixaHttpCoordinator(
                   defaultApiInterval: Duration.zero,
                   hostIntervals: const <String, Duration>{},
                 )),
       _pinnedDioBuilder = pinnedDioBuilder ?? _defaultPinnedDioBuilder;

  AppPluginHttpClient._inBackground(AppPluginHttpClient other)
    : _dio = other._dio,
      _customDio = other._customDio,
      _guard = other._guard,
      _coordinator = other._coordinator,
      _pinnedDioBuilder = other._pinnedDioBuilder,
      plugin = other.plugin,
      sourceBaseUrl = other.sourceBaseUrl,
      resolveDns = other.resolveDns,
      maxResponseBytes = other.maxResponseBytes,
      enableConditionalCache = other.enableConditionalCache,
      isBackground = true;

  /// The same client, but its requests let everyone else's go first.
  AppPluginHttpClient inBackground() => AppPluginHttpClient._inBackground(this);

  final Dio _dio;
  final bool _customDio;
  final PluginSecurityGuard _guard;
  final OrbixaHttpCoordinator _coordinator;
  final PinnedDioBuilder _pinnedDioBuilder;
  final Plugin? plugin;
  final String? sourceBaseUrl;
  final bool resolveDns;
  final int maxResponseBytes;
  final bool enableConditionalCache;

  /// Whether nobody is waiting for the answers on screen.
  final bool isBackground;
  static const int _maxRedirects = 5;
  static const Set<int> _redirectStatuses = {301, 302, 303, 307, 308};

  @override
  Future<PluginHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) => _request(
    'GET',
    url,
    headers: headers,
    useConditionalCache: enableConditionalCache,
    applyApiRateLimit: true,
  );

  @override
  Future<PluginHttpResponse> head(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) => _request(
    'HEAD',
    url,
    headers: headers,
    useConditionalCache: false,
    applyApiRateLimit: true,
  );

  /// Fetches [url] as raw bytes using the same DNS-pinned multi-IP fallback,
  /// redirect validation, and [maxResponseBytes] streaming cap.
  ///
  /// Pass [cancelToken] to abort an in-flight read when the caller no longer
  /// needs the payload (for example a catalog tile leaving the cache extent).
  /// Media CDN hosts stay unthrottled; this path does not apply API 1 req/s.
  Future<AppBinaryHttpResponse> getBytes(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
    CancelToken? cancelToken,
  }) => _requestRaw(
    'GET',
    url,
    headers: headers,
    useConditionalCache: false,
    applyApiRateLimit: false,
    cancelToken: cancelToken,
  );

  Future<PluginHttpResponse> _request(
    String method,
    Uri url, {
    Map<String, String> headers = const <String, String>{},
    required bool useConditionalCache,
    required bool applyApiRateLimit,
  }) async {
    final raw = await _requestRaw(
      method,
      url,
      headers: headers,
      useConditionalCache: useConditionalCache,
      applyApiRateLimit: applyApiRateLimit,
    );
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
    required bool useConditionalCache,
    required bool applyApiRateLimit,
    CancelToken? cancelToken,
  }) async {
    final requestKey = url.toString();
    final cachedEntry = (method == 'GET' && useConditionalCache)
        ? _coordinator.getConditionalEntry(requestKey)
        : null;

    final requestHeaders = Map<String, String>.from(headers);
    if (cachedEntry != null) {
      final hasIms = requestHeaders.keys.any(
        (k) => k.toLowerCase() == 'if-modified-since',
      );
      final hasInm = requestHeaders.keys.any(
        (k) => k.toLowerCase() == 'if-none-match',
      );
      if (!hasIms &&
          cachedEntry.lastModified != null &&
          cachedEntry.lastModified!.isNotEmpty) {
        requestHeaders['If-Modified-Since'] = cachedEntry.lastModified!;
      }
      if (!hasInm && cachedEntry.etag != null && cachedEntry.etag!.isNotEmpty) {
        requestHeaders['If-None-Match'] = cachedEntry.etag!;
      }
    }

    var currentUri = url;
    late Response<ResponseBody> response;

    for (var hop = 0; hop <= _maxRedirects; hop++) {
      _throwIfCancelled(cancelToken);
      if (plugin != null) {
        _guard.enforceDomainAccess(
          plugin: plugin!,
          targetUri: currentUri,
          sourceBaseUrl: sourceBaseUrl,
        );
      } else {
        _guard.validateRemoteUri(currentUri);
      }

      if (applyApiRateLimit) {
        await _coordinator.acquireRateLimitSlot(
          currentUri.host,
          background: isBackground,
        );
      } else {
        await _coordinator.acquireRateLimitSlot(
          currentUri.host,
          minInterval: Duration.zero,
        );
      }
      _throwIfCancelled(cancelToken);

      final client = await _acquireClientForHop(currentUri);
      try {
        response = await client.request<ResponseBody>(
          currentUri.toString(),
          cancelToken: cancelToken,
          options: Options(
            method: method,
            headers: requestHeaders,
            followRedirects: false,
            validateStatus: (status) => status != null && status < 600,
            responseType: ResponseType.stream,
          ),
        );
      } on DioException catch (e) {
        if (!_customDio &&
            resolveDns &&
            (e.type == DioExceptionType.connectionError ||
                e.type == DioExceptionType.connectionTimeout ||
                e.type == DioExceptionType.badCertificate ||
                e.error is SocketException ||
                e.error is HandshakeException)) {
          _coordinator.evictPinnedClient(currentUri);
        }
        rethrow;
      }

      final status = response.statusCode ?? 0;
      if (_redirectStatuses.contains(status)) {
        await response.data?.stream.drain<void>();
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

      if (status == 429 || status == 503) {
        _coordinator.recordRetryAfter(
          currentUri.host,
          flatHeaders['retry-after'],
        );
      }

      if (status == 304) {
        await response.data?.stream.drain<void>();
        if (cachedEntry != null) {
          final mergedHeaders = <String, String>{
            ...cachedEntry.headers,
            ...flatHeaders,
          };
          final updated = ConditionalCacheEntry(
            bytes: cachedEntry.bytes,
            headers: mergedHeaders,
            lastModified:
                flatHeaders['last-modified'] ?? cachedEntry.lastModified,
            etag: flatHeaders['etag'] ?? cachedEntry.etag,
            finalUrl: cachedEntry.finalUrl ?? currentUri.toString(),
          );
          _coordinator.putConditionalEntry(requestKey, updated);
          return AppBinaryHttpResponse(
            statusCode: 200,
            bytes: cachedEntry.bytes,
            headers: mergedHeaders,
            finalUrl: updated.finalUrl,
            fromNotModifiedCache: true,
          );
        }
        return AppBinaryHttpResponse(
          statusCode: 304,
          bytes: Uint8List(0),
          headers: flatHeaders,
          finalUrl: currentUri.toString(),
        );
      }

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
          _throwIfCancelled(cancelToken);
          if (builder.length + chunk.length > maxResponseBytes) {
            throw const PluginSecurityException(
              'HTTP response exceeds maximum allowed size.',
            );
          }
          builder.add(chunk);
        }
      }

      final bytes = builder.takeBytes();
      final finalUrl = currentUri.toString();
      if (method == 'GET' && useConditionalCache && status == 200) {
        _coordinator.putConditionalEntry(
          requestKey,
          ConditionalCacheEntry(
            bytes: bytes,
            headers: flatHeaders,
            lastModified: flatHeaders['last-modified'],
            etag: flatHeaders['etag'],
            finalUrl: finalUrl,
          ),
        );
      }

      return AppBinaryHttpResponse(
        statusCode: status,
        bytes: bytes,
        headers: flatHeaders,
        finalUrl: finalUrl,
      );
    }

    throw const PluginSecurityException('HTTP request did not complete.');
  }

  void _throwIfCancelled(CancelToken? cancelToken) {
    if (cancelToken != null && cancelToken.isCancelled) {
      throw cancelToken.cancelError!;
    }
  }

  Future<Dio> _acquireClientForHop(Uri uri) async {
    if (_customDio || !resolveDns) {
      return _dio;
    }
    final pooled = _coordinator.getPinnedClient(uri);
    if (pooled != null) {
      return pooled.dio;
    }
    final pinned = await _guard.validateResolvedHost(
      uri,
      lookup: _coordinator.resolveHost,
    );
    final hopDio = _pinnedDioBuilder(_dio.options, pinned);
    _coordinator.putPinnedClient(uri, dio: hopDio, pinnedAddresses: pinned);
    return hopDio;
  }

  /// Builds a Dio client whose TCP connections pin to [pinned] addresses,
  /// preventing DNS rebinding between lookup and connect.
  static Dio buildPinnedDio(
    BaseOptions options,
    List<InternetAddress> pinned,
  ) => _defaultPinnedDioBuilder(options, pinned);

  static Dio _defaultPinnedDioBuilder(
    BaseOptions options,
    List<InternetAddress> pinned,
  ) {
    final addresses = List<InternetAddress>.unmodifiable(pinned);
    final hopDio = Dio(options);
    hopDio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final httpClient = HttpClient()
          ..idleTimeout = const Duration(seconds: 30)
          ..maxConnectionsPerHost = 6;
        httpClient.connectionFactory = (targetUri, proxyHost, proxyPort) async {
          final port = targetUri.hasPort
              ? targetUri.port
              : (targetUri.scheme == 'https' ? 443 : 80);
          final task = await connectPinned(addresses, port);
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

  /// Connects to the first reachable address in [addresses], falling back
  /// sequentially across IPv6/IPv4 candidates until one succeeds.
  static Future<ConnectionTask<Socket>> connectPinned(
    List<InternetAddress> addresses,
    int port, {
    PinnedSocketConnector? connector,
  }) async {
    final connect =
        connector ??
        (InternetAddress addr, int p, {required Duration timeout}) =>
            Socket.connect(addr, p, timeout: timeout);
    Object? lastError;
    for (final addr in addresses) {
      try {
        final socket = await connect(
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
