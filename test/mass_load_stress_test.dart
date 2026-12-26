import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/main.dart';
import 'package:orbixa/services/download_service.dart';
import 'package:path/path.dart' as p;

import 'support/test_app.dart';

/// 1x1 PNG. Extra bytes are appended per download so hashes differ.
final Uint8List _png = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _BulkAdapter implements HttpClientAdapter {
  _BulkAdapter();

  Duration delay = Duration.zero;
  String mode = 'unique';
  String cancelError = 'paused';
  int active = 0;
  int peak = 0;
  final Map<String, Completer<void>> holds = <String, Completer<void>>{};

  Uint8List _body(String id) {
    if (mode == 'script') {
      return Uint8List.fromList('<script>alert(1)</script>'.codeUnits);
    }
    if (mode == 'same') return _png;
    return Uint8List.fromList(<int>[..._png, ...id.codeUnits]);
  }

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    active += 1;
    if (active > peak) peak = active;
    try {
      if (options.method == 'HEAD') {
        return ResponseBody.fromString(
          '',
          200,
          headers: {
            'accept-ranges': ['bytes'],
            Headers.contentLengthHeader: ['8'],
          },
        );
      }
      final id = options.uri.queryParameters['id'] ?? 'x';
      var cancelled = false;
      if (mode == 'hold') {
        final hold = holds.putIfAbsent(id, Completer<void>.new);
        if (cancelFuture != null) {
          unawaited(
            cancelFuture.then((_) {
              cancelled = true;
              if (!hold.isCompleted) hold.complete();
            }),
          );
        }
        await hold.future;
        if (cancelled) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.cancel,
            error: cancelError,
          );
        }
      } else if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
      if (mode == 'huge') {
        return ResponseBody.fromBytes(
          Uint8List(400),
          200,
          headers: {
            Headers.contentLengthHeader: ['400'],
          },
        );
      }
      final bytes = _body(id);
      return ResponseBody.fromBytes(
        bytes,
        200,
        headers: {
          Headers.contentLengthHeader: ['${bytes.length}'],
          Headers.contentTypeHeader: ['image/png'],
        },
      );
    } finally {
      active -= 1;
    }
  }
}

Attachment _att({
  required String id,
  String filename = 'photo',
  String extension = 'jpg',
  String? url,
}) {
  return Attachment(
    attachmentId: id,
    sourceId: 'fourchan',
    boardId: 'b',
    threadId: '1',
    postId: id,
    filename: filename,
    extension: extension,
    mimeType: 'image/jpeg',
    mediaUrl: url ?? 'https://cdn.example.org/file.jpg?id=$id',
    fileSizeBytes: 128,
  );
}

Future<void> _flushRealIo(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
  });
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mass download', () {
    late Directory tmp;
    late OrbixaDatabase db;
    late _BulkAdapter adapter;
    late DownloadService svc;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('orbixa_mass_dl_');
      db = OrbixaDatabase.openInMemory();
      adapter = _BulkAdapter();
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      svc = DownloadService(
        database: db,
        downloadsDirectory: tmp.path,
        dio: dio,
        resolveDns: false,
        maxConcurrentDownloads: 3,
        maxFileBytes: 200,
      );
    });

    tearDown(() async {
      db.close();
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('enqueueing the same file in a burst keeps every queue row', () {
      final ids = <String>{};
      for (var i = 0; i < 200; i++) {
        ids.add(svc.enqueue(_att(id: 'same')).id);
      }
      expect(ids, hasLength(200));
      expect(svc.getQueue(), hasLength(200));
    });

    test('a thread batch of 240 attachments all stay inside the sandbox', () {
      final posts = List<Post>.generate(80, (i) {
        return Post(
          sourceId: 'fourchan',
          boardId: 'b',
          threadId: '9',
          postId: '$i',
          timestamp: DateTime(2026, 12, 1),
          isOp: i == 0,
          attachments: [
            _att(id: 'a$i', filename: '../../etc/passwd'),
            _att(id: 'b$i', filename: 'image'),
            _att(id: 'c$i', filename: 'photo name'),
          ],
        );
      });
      final thread = Thread(
        sourceId: 'fourchan',
        boardId: 'b',
        threadId: '9',
        subject: 'batch',
        replyCount: posts.length - 1,
        opPost: posts.first,
        posts: posts,
      );
      final queued = svc.enqueueThreadBatch(thread);
      expect(queued, hasLength(240));
      final root = p.canonicalize(tmp.path);
      for (final item in queued) {
        expect(p.isWithin(root, p.canonicalize(item.destinationPath)), isTrue);
      }
    });

    test('concurrent downloads honor the concurrency cap', () async {
      adapter.delay = const Duration(milliseconds: 60);
      final queued = [
        for (var i = 0; i < 9; i++)
          svc.enqueue(_att(id: 'cap$i', filename: 'cap$i')),
      ];
      final results = await Future.wait(queued.map(svc.processDownload));
      expect(
        results.every((d) => d.status == DownloadStatus.completed),
        isTrue,
      );
      expect(adapter.peak, lessThanOrEqualTo(3));
      expect(db.getMediaFiles(), hasLength(9));
    });

    test(
      'identical filenames downloaded together each get their own file',
      () async {
        adapter.delay = const Duration(milliseconds: 30);
        final queued = [
          for (var i = 0; i < 8; i++)
            svc.enqueue(
              _att(id: 'dupname$i', filename: 'photo', extension: 'jpg'),
            ),
        ];
        final results = await Future.wait(queued.map(svc.processDownload));
        expect(
          results.every((d) => d.status == DownloadStatus.completed),
          isTrue,
          reason: results.map((d) => d.errorMessage).join(' | '),
        );
        final paths = results.map((d) => d.destinationPath).toSet();
        expect(paths, hasLength(8));
        final root = p.canonicalize(tmp.path);
        for (final path in paths) {
          expect(p.isWithin(root, p.canonicalize(path)), isTrue);
          expect(File(path).existsSync(), isTrue);
        }
      },
    );

    test('identical bytes are stored once', () async {
      adapter.mode = 'same';
      final queued = [
        for (var i = 0; i < 6; i++) svc.enqueue(_att(id: 'hash$i')),
      ];
      for (final item in queued) {
        final done = await svc.processDownload(item);
        expect(done.status, DownloadStatus.completed);
      }
      expect(db.getMediaFiles(), hasLength(1));
      expect(
        svc.getQueue().every((d) => d.status == DownloadStatus.completed),
        isTrue,
      );
    });

    test('script payloads and oversized files are rejected', () async {
      adapter.mode = 'script';
      final script = await svc.processDownload(svc.enqueue(_att(id: 'evil')));
      expect(script.status, DownloadStatus.failed);
      expect(script.errorMessage, contains('Blocked by security'));
      expect(
        Directory(tmp.path).listSync(recursive: true).whereType<File>(),
        isEmpty,
      );

      adapter.mode = 'huge';
      final huge = await svc.processDownload(svc.enqueue(_att(id: 'big')));
      expect(huge.status, DownloadStatus.failed);
      expect(huge.errorMessage, contains('Blocked by security'));
      expect(
        Directory(tmp.path).listSync(recursive: true).whereType<File>(),
        isEmpty,
      );
    });

    test(
      'pause and cancel during a held download leave a clean queue',
      () async {
        adapter.mode = 'hold';
        final first = svc.enqueue(_att(id: 'hold-a'));
        final running = svc.processDownload(first);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        svc.pause(first);
        final paused = await running;
        expect(paused.status, DownloadStatus.paused);

        adapter.mode = 'hold';
        final second = svc.enqueue(_att(id: 'hold-b'));
        final running2 = svc.processDownload(second);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        adapter.cancelError = 'canceled';
        svc.cancel(second);
        final canceled = await running2;
        expect(canceled.status, DownloadStatus.canceled);
        expect(
          Directory(
            tmp.path,
          ).listSync(recursive: true).where((e) => e.path.endsWith('.part')),
          isEmpty,
        );
      },
    );
  });

  testWidgets('phone survives a large catalog, thread, and download queue', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final now = DateTime(2026, 12, 1);

    for (var i = 0; i < 120; i++) {
      db.upsertDownload(
        Download(
          id: 'q$i',
          attachmentId: 'att$i',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '$i',
          url: 'https://cdn.example.org/$i.jpg',
          destinationPath: '/tmp/unused/$i.jpg',
          filename: 'very-long-original-filename-$i.jpg',
          status: i.isEven ? DownloadStatus.queued : DownloadStatus.failed,
          createdAt: now,
          updatedAt: now,
          errorMessage: i.isEven
              ? null
              : 'HTTP 500 from the origin while saving a long name',
        ),
      );
      db.upsertMediaFile(
        MediaFile(
          id: 'media$i',
          attachmentId: 'att$i',
          sourceId: 'fourchan',
          localPath: '/tmp/missing/media$i.jpg',
          mimeType: i % 5 == 0 ? 'video/mp4' : 'image/jpeg',
          fileSizeBytes: 240000 + i,
          sha256Hash: 'abc$i',
          createdAt: now,
          width: 800,
          height: 600,
        ),
      );
    }

    const board = Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
    );
    final threads = List<Thread>.generate(100, (i) {
      final post = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '$i',
        postId: '$i',
        timestamp: now,
        subject: 'Loaded thread $i',
        commentText: 'Body $i',
        isOp: true,
        attachments: [
          _att(id: 'thumb$i', url: 'file:///tmp/orbixa-missing/thumb$i.jpg'),
        ],
      );
      return Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '$i',
        subject: 'Loaded thread $i',
        replyCount: 20,
        imageCount: 3,
        opPost: post,
        posts: [post],
      );
    });
    final heavyPosts = List<Post>.generate(40, (i) {
      return Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '0',
        postId: '$i',
        timestamp: now.add(Duration(minutes: i)),
        subject: i == 0 ? 'Loaded thread 0' : null,
        commentText: 'Reply $i >>${i == 0 ? 0 : i - 1}',
        isOp: i == 0,
        attachments: [
          for (var n = 0; n < 3; n++)
            _att(
              id: 'p${i}_$n',
              filename: 'frame',
              url: 'file:///tmp/orbixa-missing/p${i}_$n.jpg',
            ),
        ],
      );
    });
    final heavy = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '0',
      subject: 'Loaded thread 0',
      replyCount: heavyPosts.length - 1,
      opPost: heavyPosts.first,
      posts: heavyPosts,
    );

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const [board]),
          catalogProvider.overrideWith((_, _) async => threads),
          threadProvider.overrideWith((_, _) async => heavy),
        ],
        child: const OrbixaApp(initialLocation: '/search'),
      ),
    );
    await _flushRealIo(tester);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('/g/ — Technology'));
    await _flushRealIo(tester);
    expect(tester.takeException(), isNull);

    final catalogList = find.byType(Scrollable).first;
    for (var i = 0; i < 5; i++) {
      await tester.fling(catalogList, const Offset(0, -1200), 5000);
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
    }

    await tester.tap(find.text('Loaded thread 0').first);
    await _flushRealIo(tester);
    expect(tester.takeException(), isNull);
    final threadList = find.byType(ListView).hitTestable().first;
    expect(threadList, findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.fling(threadList, const Offset(0, -700), 3000);
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
    }

    // Scrolling back up restores the tabs hidden while reading down.
    await tester.drag(threadList, const Offset(0, 150));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tapAppTab(tester, 'Media');
    await _flushRealIo(tester);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('files'), findsWidgets);

    final library = find.byType(Scrollable).last;
    await tester.fling(library, const Offset(0, -1000), 4000);
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Wall'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Downloads'));
    await _flushRealIo(tester);
    expect(find.text('Resume All'), findsOneWidget);
    final queue = find.byType(Scrollable).last;
    for (var i = 0; i < 4; i++) {
      await tester.fling(queue, const Offset(0, -1400), 5000);
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a phone can page through a large media set', (tester) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final attachments = List<Attachment>.generate(80, (i) {
      return _att(
        id: 'view$i',
        filename: i.isEven ? 'wide-original-name' : 'clip',
        extension: i.isEven ? 'png' : 'webm',
        url: 'file:///tmp/orbixa-missing/view$i.${i.isEven ? 'png' : 'webm'}',
      );
    });

    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(home: MediaViewerScreen(attachments: attachments)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('More media actions'), findsOneWidget);
    expect(find.textContaining('1/80'), findsOneWidget);

    final page = find.byType(PageView);
    for (var i = 0; i < 6; i++) {
      await tester.fling(page, const Offset(0, -400), 2000);
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    }

    await tester.tap(find.byTooltip('More media actions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Grid Overview'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    final grid = find.byType(GridView);
    await tester.fling(grid, const Offset(0, -900), 3000);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
  });
}
