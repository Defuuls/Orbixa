import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/services/download_service.dart';

/// 1x1 PNG used as a transferable payload.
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

class _ChunkedAdapter implements HttpClientAdapter {
  _ChunkedAdapter({
    this.acceptRanges = true,
    this.chunkDelay = const Duration(milliseconds: 80),
    this.failStatus,
    this.holdGetUntil,
  });

  final bool acceptRanges;
  final Duration chunkDelay;
  final int? failStatus;
  final Completer<void>? holdGetUntil;
  int active = 0;
  int peak = 0;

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
            if (acceptRanges) 'accept-ranges': ['bytes'],
            Headers.contentLengthHeader: ['${_png.length}'],
          },
        );
      }
      if (failStatus != null) {
        return ResponseBody.fromString(
          'fail',
          failStatus!,
          headers: {
            Headers.contentLengthHeader: ['4'],
          },
        );
      }

      if (holdGetUntil != null) {
        await holdGetUntil!.future;
      }

      // Slow chunked body so mid-transfer progress upserts are observable.
      final controller = StreamController<Uint8List>();
      unawaited(() async {
        for (var i = 0; i < _png.length; i++) {
          if (chunkDelay > Duration.zero) {
            await Future<void>.delayed(chunkDelay);
          }
          controller.add(Uint8List.fromList([_png[i]]));
        }
        await controller.close();
      }());

      return ResponseBody(
        controller.stream,
        200,
        headers: {
          Headers.contentLengthHeader: ['${_png.length}'],
          Headers.contentTypeHeader: ['image/png'],
        },
      );
    } finally {
      active -= 1;
    }
  }
}

Attachment _att({required String id, int fileSizeBytes = 0}) {
  return Attachment(
    attachmentId: id,
    sourceId: 'fourchan',
    boardId: 'b',
    threadId: '1',
    postId: id,
    filename: 'photo',
    extension: 'png',
    mimeType: 'image/png',
    mediaUrl: 'https://cdn.example.org/file.png?id=$id',
    fileSizeBytes: fileSizeBytes,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('download progress / resume UX', () {
    late Directory tmp;
    late OrbixaDatabase db;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('orbixa_dl_progress_');
      db = OrbixaDatabase.openInMemory();
    });

    tearDown(() async {
      db.close();
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('processDownload upserts bytesReceived during transfer', () async {
      final adapter = _ChunkedAdapter(
        chunkDelay: const Duration(milliseconds: 40),
      );
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final svc = DownloadService(
        database: db,
        downloadsDirectory: tmp.path,
        dio: dio,
        resolveDns: false,
        maxFileBytes: 1024 * 1024,
      );

      final queued = svc.enqueue(_att(id: 'live', fileSizeBytes: _png.length));
      final running = svc.processDownload(queued);

      var sawMidProgress = false;
      for (var i = 0; i < 40 && !sawMidProgress; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final row = db.getDownloads().firstWhere((d) => d.id == queued.id);
        if (row.status == DownloadStatus.downloading &&
            row.bytesReceived > 0 &&
            row.bytesReceived < _png.length) {
          sawMidProgress = true;
        }
        if (row.status == DownloadStatus.completed) break;
      }

      final done = await running;
      expect(done.status, DownloadStatus.completed);
      expect(sawMidProgress, isTrue);
      expect(done.bytesReceived, _png.length);
      expect(done.totalBytes, _png.length);
    });

    test(
      'non-range hosts discard partials and mark Restarting (no resume)',
      () async {
        final holdGet = Completer<void>();
        final adapter = _ChunkedAdapter(
          acceptRanges: false,
          chunkDelay: Duration.zero,
          holdGetUntil: holdGet,
        );
        final dio = Dio();
        dio.httpClientAdapter = adapter;
        final svc = DownloadService(
          database: db,
          downloadsDirectory: tmp.path,
          dio: dio,
          resolveDns: false,
        );

        final queued = svc.enqueue(_att(id: 'noreange'));
        // Legacy shared .part name is still recognized by DownloadService.
        final partial = File('${queued.destinationPath}.part');
        await partial.parent.create(recursive: true);
        await partial.writeAsBytes(List<int>.filled(12, 7));

        final running = svc.processDownload(queued);
        // HEAD runs first; after Accept-Ranges fails the service upserts restart copy
        // and only then waits on GET (held here).
        Download? mid;
        for (var i = 0; i < 50; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          final rows = db.getDownloads().where((d) => d.id == queued.id);
          if (rows.isEmpty) continue;
          final row = rows.first;
          if (row.status == DownloadStatus.downloading &&
              row.errorMessage == kRestartingNoResumeMessage) {
            mid = row;
            break;
          }
        }
        expect(mid, isNotNull);
        expect(mid!.bytesReceived, 0);
        expect(mid.supportsRange, isFalse);
        holdGet.complete();

        final done = await running;
        expect(done.status, DownloadStatus.completed);
        expect(done.supportsRange, isFalse);
        expect(done.errorMessage == null || done.errorMessage!.isEmpty, isTrue);
      },
    );

    test('HTTP failures store describeOrbixaError summary', () async {
      final adapter = _ChunkedAdapter(failStatus: 404);
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final svc = DownloadService(
        database: db,
        downloadsDirectory: tmp.path,
        dio: dio,
        resolveDns: false,
      );

      final failed = await svc.processDownload(
        svc.enqueue(_att(id: 'missing')),
      );
      expect(failed.status, DownloadStatus.failed);
      expect(failed.errorMessage, isNot(contains('DioException')));
      expect(failed.errorMessage, contains('Not found'));
    });

    test(
      'concurrent processDownload calls honor maxConcurrentDownloads',
      () async {
        final adapter = _ChunkedAdapter(
          chunkDelay: const Duration(milliseconds: 30),
        );
        final dio = Dio();
        dio.httpClientAdapter = adapter;
        final svc = DownloadService(
          database: db,
          downloadsDirectory: tmp.path,
          dio: dio,
          resolveDns: false,
          maxConcurrentDownloads: 2,
        );

        final queued = [
          for (var i = 0; i < 6; i++) svc.enqueue(_att(id: 'c$i')),
        ];
        final results = await Future.wait(queued.map(svc.processDownload));
        expect(
          results.every((d) => d.status == DownloadStatus.completed),
          isTrue,
        );
        expect(adapter.peak, lessThanOrEqualTo(2));
      },
    );
  });
}
