import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/core/networking/app_http_client.dart';
import 'package:orbixa/core/networking/encrypted_dns.dart';
import 'package:orbixa/core/networking/http_coordinator.dart';

void main() {
  group('OrbixaHttpCoordinator rate limiter (A3)', () {
    test(
      'staggers concurrent requests to 4chan API at 1 req/s without bursting',
      () async {
        final now = DateTime.utc(2026, 12, 14, 18, 0, 0);
        final recordedDelays = <Duration>[];
        final coordinator = OrbixaHttpCoordinator(
          clock: () => now,
          delay: (d) async => recordedDelays.add(d),
        );

        await Future.wait([
          coordinator.acquireRateLimitSlot('a.4cdn.org'),
          coordinator.acquireRateLimitSlot('a.4cdn.org'),
          coordinator.acquireRateLimitSlot('a.4cdn.org'),
        ]);

        // First request runs immediately; 2nd waits 1s; 3rd waits 2s.
        expect(recordedDelays, const [
          Duration(seconds: 1),
          Duration(seconds: 2),
        ]);
      },
    );

    group('who goes first', () {
      const host = 'a.4cdn.org';
      late DateTime now;
      late List<Completer<void>> waits;
      late OrbixaHttpCoordinator coordinator;
      late List<String> sent;

      setUp(() {
        now = DateTime.utc(2026, 12, 23);
        waits = [];
        sent = [];
        coordinator = OrbixaHttpCoordinator(
          clock: () => now,
          delay: (d) {
            final wait = Completer<void>();
            waits.add(wait);
            return wait.future.then((_) => now = now.add(d));
          },
        );
      });

      void ask(String name, {bool background = false}) => unawaited(
        coordinator
            .acquireRateLimitSlot(host, background: background)
            .then((_) => sent.add('$name@${now.second}')),
      );

      Future<void> nextSecond() async {
        waits.last.complete();
        await pumpEventQueue();
      }

      test('a tapped thread passes boards that asked before it', () async {
        for (final board in ['g', 'p', 'v']) {
          ask(board, background: true);
        }
        await pumpEventQueue();
        ask('thread');
        ask('second thread');
        for (var i = 0; i < 4; i++) {
          await nextSecond();
        }
        expect(sent, ['g@0', 'thread@1', 'second thread@2', 'p@3', 'v@4']);
      });

      test('a Retry-After during the wait is kept to', () async {
        ask('g', background: true);
        ask('p', background: true);
        await pumpEventQueue();
        coordinator.recordRetryAfter(host, '10');
        await nextSecond();
        expect(sent, ['g@0']);
        await nextSecond();
        expect(sent, ['g@0', 'p@10']);
      });

      test('the limit still holds after the line was empty', () async {
        ask('g');
        await pumpEventQueue();
        ask('thread');
        await pumpEventQueue();
        expect(sent, ['g@0']);
        await nextSecond();
        expect(sent, ['g@0', 'thread@1']);
      });

      test('another host does not wait', () async {
        ask('g');
        ask('p');
        await pumpEventQueue();
        await coordinator.acquireRateLimitSlot('chan.example');
        expect(sent, ['g@0']);
      });
    });

    test('catalog prefetch still sees 4chan API hosts at 1 req/s', () {
      final coordinator = OrbixaHttpCoordinator();
      expect(
        OrbixaHttpCoordinator.isFourChanApiHost('boards.4chan.org'),
        isTrue,
      );
      expect(
        coordinator.minIntervalForHost('a.4cdn.org'),
        OrbixaHttpCoordinator.fourChanApiMinInterval,
      );
    });

    test('does not throttle media CDN unless Retry-After is active', () async {
      final now = DateTime.utc(2026, 12, 14, 18, 0, 0);
      final recordedDelays = <Duration>[];
      final coordinator = OrbixaHttpCoordinator(
        clock: () => now,
        delay: (d) async => recordedDelays.add(d),
      );

      await coordinator.acquireRateLimitSlot('i.4cdn.org');
      await coordinator.acquireRateLimitSlot('i.4cdn.org');
      expect(recordedDelays, isEmpty);

      coordinator.recordRetryAfter('i.4cdn.org', '5');
      await coordinator.acquireRateLimitSlot('i.4cdn.org');
      expect(recordedDelays, const [Duration(seconds: 5)]);
    });
  });

  group('Conditional GET / If-Modified-Since / 304 cache (A3)', () {
    test(
      'sends If-Modified-Since & If-None-Match and replays cached body on 304 across client instances',
      () async {
        final coordinator = OrbixaHttpCoordinator(
          defaultApiInterval: Duration.zero,
          hostIntervals: const <String, Duration>{},
        );
        final seenHeaders = <Map<String, dynamic>>[];
        var callCount = 0;

        final dio = Dio();
        dio.httpClientAdapter = _CallbackAdapter((options) {
          callCount++;
          seenHeaders.add(Map<String, dynamic>.from(options.headers));
          if (callCount == 1) {
            return ResponseBody.fromString(
              '{"posts":[{"no":100}]}',
              200,
              headers: {
                'content-type': ['application/json'],
                'last-modified': ['Mon, 14 Dec 2026 18:00:00 GMT'],
                'etag': ['"v1-etag"'],
              },
            );
          }
          return ResponseBody.fromBytes(
            const <int>[],
            304,
            headers: {
              'etag': ['"v1-etag"'],
            },
          );
        });

        final url = Uri.parse('https://a.4cdn.org/g/thread/100.json');

        // First call via client #1 populates shared coordinator cache.
        final client1 = AppPluginHttpClient(
          dio: dio,
          coordinator: coordinator,
          resolveDns: false,
        );
        final first = await client1.get(url);
        expect(first.statusCode, 200);
        expect(first.body, '{"posts":[{"no":100}]}');

        // Second call via a brand-new client #2 sharing the coordinator sends
        // conditional headers and transparently resolves 304 -> 200.
        final client2 = AppPluginHttpClient(
          dio: dio,
          coordinator: coordinator,
          resolveDns: false,
        );
        final second = await client2.get(url);
        expect(second.statusCode, 200);
        expect(second.body, '{"posts":[{"no":100}]}');
        expect(
          seenHeaders[1]['If-Modified-Since'],
          'Mon, 14 Dec 2026 18:00:00 GMT',
        );
        expect(seenHeaders[1]['If-None-Match'], '"v1-etag"');
      },
    );

    test('returns 304 cleanly when no cached body exists', () async {
      final dio = Dio();
      dio.httpClientAdapter = _CallbackAdapter(
        (_) => ResponseBody.fromBytes(const <int>[], 304),
      );
      final client = AppPluginHttpClient(dio: dio, resolveDns: false);
      final res = await client.get(
        Uri.parse('https://example.org/thread.json'),
        headers: const {'If-Modified-Since': 'Mon, 14 Dec 2026 18:00:00 GMT'},
      );
      expect(res.statusCode, 304);
      expect(res.body, isEmpty);
    });
  });

  group('60s TTL pinned-DNS connection pool (P3)', () {
    test(
      'reuses pooled Dio within TTL, re-resolves after expiry, and evicts on connection error',
      () async {
        var now = DateTime.utc(2026, 12, 14, 18, 0, 0);
        var dnsLookups = 0;
        var builtDios = 0;
        var shouldFailConnection = false;

        final coordinator = OrbixaHttpCoordinator(
          clock: () => now,
          defaultApiInterval: Duration.zero,
          hostIntervals: const <String, Duration>{},
          dnsPoolTtl: const Duration(seconds: 60),
          dnsResolver: EncryptedDnsResolver(
            enabled: false,
            systemLookup: (host) async {
              dnsLookups++;
              return [InternetAddress('93.184.216.34')];
            },
          ),
        );
        addTearDown(coordinator.clear);
        const guard = PluginSecurityGuard();

        Dio buildFakePinnedDio(
          BaseOptions options,
          List<InternetAddress> addresses,
        ) {
          builtDios++;
          final d = Dio(options);
          d.httpClientAdapter = _CallbackAdapter((req) {
            if (shouldFailConnection) {
              throw DioException(
                requestOptions: req,
                type: DioExceptionType.connectionError,
                error: const SocketException('Connection reset'),
              );
            }
            return ResponseBody.fromString('{"ok":true}', 200);
          });
          return d;
        }

        final url = Uri.parse('https://example.org/catalog.json');
        final clientA = AppPluginHttpClient(
          securityGuard: guard,
          coordinator: coordinator,
          pinnedDioBuilder: buildFakePinnedDio,
          resolveDns: true,
        );
        final clientB = AppPluginHttpClient(
          securityGuard: guard,
          coordinator: coordinator,
          pinnedDioBuilder: buildFakePinnedDio,
          resolveDns: true,
        );

        // Request 1 & Request 2 (30s later) share 1 DNS lookup and 1 pooled Dio.
        expect((await clientA.get(url)).statusCode, 200);
        now = now.add(const Duration(seconds: 30));
        expect((await clientB.get(url)).statusCode, 200);
        expect(dnsLookups, 1);
        expect(builtDios, 1);
        expect(coordinator.pinnedPoolLength, 1);

        // Advancing past 60s TTL forces DNS re-validation and a fresh Dio.
        now = now.add(const Duration(seconds: 31));
        expect((await clientA.get(url)).statusCode, 200);
        expect(dnsLookups, 2);
        expect(builtDios, 2);

        // Connection error evicts the pooled client so next call re-resolves DNS.
        shouldFailConnection = true;
        await expectLater(() => clientA.get(url), throwsA(isA<DioException>()));
        expect(coordinator.pinnedPoolLength, 0);

        shouldFailConnection = false;
        expect((await clientA.get(url)).statusCode, 200);
        expect(dnsLookups, 3);
        expect(builtDios, 3);
      },
    );
  });

  group(
    'AppPluginHttpClient security, streaming caps, and multi-IP fallback (T1)',
    () {
      test('blocks redirect hop to disallowed plugin domain', () async {
        const restrictedPlugin = Plugin(
          id: 'test.restricted',
          name: 'Restricted',
          version: '1.0.0',
          description: 'Only allows a.4cdn.org',
          softwareType: SourceSoftwareType.fourChan,
          supportedDomains: ['a.4cdn.org'],
          capabilities: <PluginCapability>{},
        );

        final dio = Dio();
        dio.httpClientAdapter = _CallbackAdapter((req) {
          if (req.uri.host == 'a.4cdn.org') {
            return ResponseBody.fromBytes(
              const <int>[],
              302,
              headers: {
                'location': ['https://evil.example.net/steal'],
              },
            );
          }
          return ResponseBody.fromString('should never reach', 200);
        });

        final client = AppPluginHttpClient(
          dio: dio,
          plugin: restrictedPlugin,
          sourceBaseUrl: 'https://a.4cdn.org',
          resolveDns: false,
        );

        await expectLater(
          () => client.get(Uri.parse('https://a.4cdn.org/g/catalog.json')),
          throwsA(isA<PluginSecurityException>()),
        );
      });

      test('blocks redirect chains exceeding max redirects', () async {
        final dio = Dio();
        var hop = 0;
        dio.httpClientAdapter = _CallbackAdapter((req) {
          hop++;
          return ResponseBody.fromBytes(
            const <int>[],
            302,
            headers: {
              'location': ['https://example.org/step/$hop'],
            },
          );
        });

        final client = AppPluginHttpClient(dio: dio, resolveDns: false);
        await expectLater(
          () => client.get(Uri.parse('https://example.org/step/0')),
          throwsA(
            isA<PluginSecurityException>().having(
              (e) => e.message,
              'message',
              contains('Too many redirects'),
            ),
          ),
        );
      });

      test(
        'enforces streaming maxResponseBytes cap even without Content-Length',
        () async {
          final dio = Dio();
          dio.httpClientAdapter = _CallbackAdapter((_) {
            // Stream 3 chunks of 50 bytes = 150 bytes (> 100 byte cap).
            final stream = Stream<Uint8List>.fromIterable([
              Uint8List.fromList(utf8.encode('a' * 50)),
              Uint8List.fromList(utf8.encode('b' * 50)),
              Uint8List.fromList(utf8.encode('c' * 50)),
            ]);
            return ResponseBody(stream, 200);
          });

          final client = AppPluginHttpClient(
            dio: dio,
            resolveDns: false,
            maxResponseBytes: 100,
          );

          await expectLater(
            () => client.getBytes(Uri.parse('https://example.org/large.bin')),
            throwsA(
              isA<PluginSecurityException>().having(
                (e) => e.message,
                'message',
                contains('exceeds maximum allowed size'),
              ),
            ),
          );
        },
      );

      test(
        'getBytes aborts an unfinished stream when CancelToken is cancelled',
        () async {
          final dio = Dio();
          final started = Completer<void>();
          dio.httpClientAdapter = _CancelAwareBytesAdapter(started: started);
          final client = AppPluginHttpClient(dio: dio, resolveDns: false);
          final token = CancelToken();

          final pending = client.getBytes(
            Uri.parse('https://cdn.example.com/slow.png'),
            cancelToken: token,
          );
          await started.future;
          token.cancel('tile left cache extent');
          await expectLater(pending, throwsA(isA<DioException>()));
        },
      );

      test(
        'connectPinned falls back from failing first IP to reachable second IP',
        () async {
          final server = await ServerSocket.bind(
            InternetAddress.loopbackIPv4,
            0,
          );
          addTearDown(server.close);

          final attempted = <String>[];
          final task = await AppPluginHttpClient.connectPinned(
            [
              InternetAddress('203.0.113.10'), // Fails in fake connector
              InternetAddress
                  .loopbackIPv4, // Connects to local ephemeral server
            ],
            server.port,
            connector: (addr, port, {required Duration timeout}) async {
              attempted.add(addr.address);
              if (addr.address == '203.0.113.10') {
                throw const SocketException('Network unreachable');
              }
              return Socket.connect(addr, port, timeout: timeout);
            },
          );

          final socket = await task.socket;
          addTearDown(socket.destroy);
          expect(attempted, ['203.0.113.10', '127.0.0.1']);
        },
      );
    },
  );
}

class _CallbackAdapter implements HttpClientAdapter {
  _CallbackAdapter(this._handler);

  final ResponseBody Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _CancelAwareBytesAdapter implements HttpClientAdapter {
  _CancelAwareBytesAdapter({required this.started});

  final Completer<void> started;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (!started.isCompleted) started.complete();
    final hold = Completer<ResponseBody>();
    if (cancelFuture != null) {
      unawaited(
        cancelFuture.then((_) {
          if (!hold.isCompleted) {
            hold.completeError(
              DioException(
                requestOptions: options,
                type: DioExceptionType.cancel,
              ),
            );
          }
        }),
      );
    }
    return hold.future;
  }

  @override
  void close({bool force = false}) {}
}
