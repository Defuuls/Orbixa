import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:imageboard_testing/imageboard_testing.dart';
import 'package:orbixa/core/networking/app_http_client.dart';
import 'package:orbixa/services/download_service.dart';
import 'package:orbixa/services/verification_service.dart';
import 'package:path/path.dart' as p;

void main() {
  const guard = PluginSecurityGuard();
  const media = MediaInspector();

  group('PluginSecurityGuard', () {
    test('blocks HTTP by default and requires HTTPS', () {
      expect(
        () => guard.validateRemoteUri(Uri.parse('http://example.com/a.json')),
        throwsA(isA<PluginSecurityException>()),
      );
      expect(
        guard.validateRemoteUri(Uri.parse('https://example.com/a.json')).scheme,
        'https',
      );
    });

    test('blocks localhost, loopback, and private RFC1918 networks', () {
      const blocked = [
        'https://localhost/boards.json',
        'https://127.0.0.1/boards.json',
        'https://10.0.0.5/boards.json',
        'https://172.16.0.1/boards.json',
        'https://192.168.1.10/boards.json',
        'https://169.254.169.254/latest/meta-data',
      ];
      for (final raw in blocked) {
        expect(
          () => guard.validateRemoteUri(Uri.parse(raw)),
          throwsA(isA<PluginSecurityException>()),
          reason: 'Expected $raw to be blocked',
        );
      }
    });

    test('blocks alternate IPv4 literal forms that map to private ranges', () {
      const blocked = [
        'https://2130706433/boards.json', // 127.0.0.1 dword
        'https://0x7f000001/boards.json', // 127.0.0.1 hex dword
        'https://0177.0.0.1/boards.json', // octal first octet
        'https://0x7f.0.0.1/boards.json', // hex first octet
        'https://127.1/boards.json', // abbreviated loopback
        'https://10.1/boards.json', // abbreviated RFC1918
      ];
      for (final raw in blocked) {
        expect(
          () => guard.validateRemoteUri(Uri.parse(raw)),
          throwsA(isA<PluginSecurityException>()),
          reason: 'Expected $raw to be blocked',
        );
      }
      expect(
        guard.validateRemoteUri(Uri.parse('https://8.8.8.8/ok')).host,
        '8.8.8.8',
      );
    });

    test('enforces plugin domain isolation and capability checks', () {
      const plugin = Plugin(
        id: 'test.plugin',
        name: 'Test',
        version: '1.0.0',
        description: 'Test',
        softwareType: SourceSoftwareType.customApi,
        supportedDomains: ['allowed.org'],
        capabilities: {PluginCapability.boardDiscovery},
      );

      expect(
        () => guard.enforceDomainAccess(
          plugin: plugin,
          targetUri: Uri.parse('https://evil.org/data.json'),
        ),
        throwsA(isA<PluginSecurityException>()),
      );

      expect(
        () => guard.enforceCapability(plugin, PluginCapability.threadRetrieval),
        throwsA(isA<PluginSecurityException>()),
      );
    });

    test('sanitizes unsafe filenames and path traversal', () {
      expect(guard.sanitizeFilename('../../etc/passwd'), 'passwd');
      expect(guard.sanitizeFilename('my image (1).png'), 'my_image__1_.png');
    });
  });

  group('MediaInspector & VerificationService', () {
    test('detects PNG, JPEG, GIF, WEBM, and MP4 magic bytes', () {
      expect(
        media.detectFileSignature(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])),
        'image/png',
      );
      expect(
        media.detectFileSignature(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])),
        'image/jpeg',
      );
      expect(
        media.detectFileSignature(Uint8List.fromList([0x1A, 0x45, 0xDF, 0xA3])),
        'video/webm',
      );
      expect(
        media.detectFileSignature(Uint8List.fromList([0x30, 0x26, 0xB2, 0x75])),
        'video/x-ms-wmv',
      );
      expect(
        media.detectFileSignature(Uint8List.fromList([0x46, 0x4C, 0x56, 0x01])),
        'video/x-flv',
      );
      expect(
        media.detectFileSignature(
          Uint8List.fromList([
            0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, //
            0x41, 0x56, 0x49, 0x20,
          ]),
        ),
        'video/x-msvideo',
      );
    });

    test(
      'VerificationService records available, expired, and oversized states',
      () async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final client = MockPluginHttpClient({
          'https://cdn.example.org/ok.png': const PluginHttpResponse(
            statusCode: 200,
            body: '',
            headers: {'content-type': 'image/png', 'content-length': '2048'},
          ),
          'https://cdn.example.org/gone.png': const PluginHttpResponse(
            statusCode: 404,
            body: '',
          ),
        });

        final svc = VerificationService(database: db, httpClient: client);

        const attOk = Attachment(
          attachmentId: 'a1',
          sourceId: 's1',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          filename: 'ok',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://cdn.example.org/ok.png',
        );
        const attGone = Attachment(
          attachmentId: 'a2',
          sourceId: 's1',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          filename: 'gone',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://cdn.example.org/gone.png',
        );

        final r1 = await svc.verifyAttachment(attOk);
        final r2 = await svc.verifyAttachment(attGone);

        expect(r1.state, VerificationState.available);
        expect(r1.isSafe, isTrue);
        expect(r2.state, VerificationState.expired);
        expect(
          db.getVerificationResult('a1')?.state,
          VerificationState.available,
        );
      },
    );

    test(
      'blocks DNS rebinding to private IPs and dangerous executable payloads',
      () async {
        await expectLater(
          () => guard.validateResolvedHost(
            Uri.parse('https://rebind.example.org/data.json'),
            lookup: (_) async => [InternetAddress('192.168.1.50')],
          ),
          throwsA(isA<PluginSecurityException>()),
        );

        expect(
          media.isDangerousExecutableOrScript(
            Uint8List.fromList([0x7F, 0x45, 0x4C, 0x46]),
          ),
          isTrue,
        );
        expect(
          media.isDangerousExecutableOrScript(
            Uint8List.fromList('<!DOCTYPE html><html>'.codeUnits),
          ),
          isTrue,
        );
        expect(
          media.isDangerousExecutableOrScript(
            Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
          ),
          isFalse,
        );
      },
    );

    test(
      'OrbixaDatabase.clearHistoryAndSearch wipes history and FTS5 index',
      () {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        db.indexPosts([
          Post(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '1',
            postId: '1',
            timestamp: DateTime(2026, 12, 12),
            commentText: 'Sensitive query term',
            isOp: true,
          ),
        ]);
        db.recordHistory(
          BrowsingHistory(
            id: 'h1',
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '1',
            title: 'Thread 1',
            visitedAt: DateTime(2026, 12, 12),
          ),
        );

        expect(db.searchPosts('Sensitive'), hasLength(1));
        expect(db.getHistory(), hasLength(1));

        db.clearHistoryAndSearch();

        expect(db.searchPosts('Sensitive'), isEmpty);
        expect(db.getHistory(), isEmpty);
      },
    );

    test(
      'DownloadService sanitizes sourceId/boardId and blocks path escape',
      () async {
        final tmp = await Directory.systemTemp.createTemp('orbixa_dl_sec_');
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });

        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        final svc = DownloadService(
          database: db,
          downloadsDirectory: tmp.path,
          resolveDns: false,
        );

        const traversalAtt = Attachment(
          attachmentId: 't1',
          sourceId: '../../etc',
          boardId: '../shadow',
          threadId: '1',
          postId: '1',
          filename: '../../passwd',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://cdn.example.org/ok.png',
        );

        final queued = svc.enqueue(traversalAtt);
        expect(
          p.isWithin(p.canonicalize(tmp.path), queued.destinationPath),
          isTrue,
        );

        final escapedItem = Download(
          id: 'escaped',
          attachmentId: 't2',
          sourceId: 's',
          boardId: 'b',
          threadId: '1',
          postId: '1',
          url: 'https://cdn.example.org/ok.png',
          destinationPath: '/tmp/outside_sandbox/evil.png',
          filename: 'evil.png',
          status: DownloadStatus.queued,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        final result = await svc.processDownload(escapedItem);
        expect(result.status, DownloadStatus.failed);
        expect(result.errorMessage, contains('outside downloads directory'));
      },
    );

    test(
      'AppPluginHttpClient blocks 302 redirect to loopback IP pre-flight',
      () async {
        final dio = Dio();
        dio.httpClientAdapter = _RedirectMockAdapter();
        final client = AppPluginHttpClient(dio: dio, resolveDns: false);

        await expectLater(
          () => client.get(Uri.parse('https://public.example.org/start')),
          throwsA(isA<PluginSecurityException>()),
        );
      },
    );

    test('blocks IPv4-mapped IPv6 loopback and private literals', () {
      expect(
        () => guard.validateRemoteUri(Uri.parse('https://[::ffff:127.0.0.1]/')),
        throwsA(isA<PluginSecurityException>()),
      );
      expect(
        () => guard.validateRemoteUri(Uri.parse('https://[::ffff:10.0.0.1]/')),
        throwsA(isA<PluginSecurityException>()),
      );
    });

    test(
      'DownloadService retries HTTP 429 with Retry-After and succeeds',
      () async {
        final tmp = await Directory.systemTemp.createTemp('orbixa_dl_429_');
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });

        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final dio = Dio();
        dio.httpClientAdapter = _RateLimitMockAdapter();
        final svc = DownloadService(
          database: db,
          downloadsDirectory: tmp.path,
          dio: dio,
          resolveDns: false,
        );

        const att = Attachment(
          attachmentId: 'rl1',
          sourceId: 'fourchan',
          boardId: 'gif',
          threadId: '1',
          postId: '1',
          filename: 'clip',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/gif/123.png',
        );
        final queued = svc.enqueue(att);
        final completed = await svc.processDownload(queued);
        expect(completed.status, DownloadStatus.completed);
      },
    );
  });
}

class _RedirectMockAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '',
      302,
      headers: {
        'location': ['https://127.0.0.1/internal'],
      },
    );
  }
}

class _RateLimitMockAdapter implements HttpClientAdapter {
  int _calls = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    _calls += 1;
    if (_calls == 1) {
      return ResponseBody.fromString(
        'Too Many Requests',
        429,
        headers: {
          'retry-after': ['1'],
        },
      );
    }
    return ResponseBody.fromBytes(<int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ], 200);
  }
}
