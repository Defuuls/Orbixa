import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/core/networking/app_http_client.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
import 'package:orbixa/platform/device_performance.dart';

const _png1x1 = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

Future<void> _settleIo(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
  }
}

Future<File?> _cacheFile(
  WidgetTester tester,
  DiskMediaCache cache,
  String url,
) {
  return tester.runAsync(() => cache.getFile(url)).then((file) => file);
}

/// Waits for [url] to reach the cache, however slow the disk is. Fails after ten
/// seconds.
Future<void> _waitForCacheFile(
  WidgetTester tester,
  DiskMediaCache cache,
  String url,
) async {
  for (var i = 0; i < 250; i++) {
    if (await _cacheFile(tester, cache, url) != null) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
  }
  fail('$url never reached the cache.');
}

void main() {
  testWidgets(
    'OrbixaCachedImage paints a cached placeholder then swaps to the original',
    (tester) async {
      late Directory dir;
      late DiskMediaCache cache;
      const originalUrl = 'https://cdn.example.com/full.png';
      const thumbUrl = 'https://cdn.example.com/thumb.png';
      final originalReady = Completer<void>();

      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('orbixa_placeholder_');
        cache = DiskMediaCache(cacheDirectory: dir.path);
        await cache.putBytes(thumbUrl, _png1x1);
      });
      addTearDown(() {
        if (!originalReady.isCompleted) originalReady.complete();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final dio = Dio();
      dio.httpClientAdapter = _HoldThenPngAdapter(
        hold: originalReady.future,
        bytes: _png1x1,
      );
      final imageClient = AppPluginHttpClient(dio: dio, resolveDns: false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue(dir.path),
            diskMediaCacheProvider.overrideWithValue(cache),
            orbixaCachedImageHttpClientProvider.overrideWithValue(imageClient),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OrbixaCachedImage(
                url: originalUrl,
                placeholderUrl: thumbUrl,
                width: 120,
                height: 80,
                errorWidget: Text('failed'),
              ),
            ),
          ),
        ),
      );
      await _settleIo(tester);

      expect(find.text('failed'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      expect(await _cacheFile(tester, cache, originalUrl), isNull);

      originalReady.complete();
      await _waitForCacheFile(tester, cache, originalUrl);
      await _settleIo(tester);

      expect(find.text('failed'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    },
  );

  testWidgets(
    'MediaViewerScreen paints a disk-cached thumb while the original loads',
    (tester) async {
      late Directory dir;
      late DiskMediaCache cache;
      const originalUrl = 'https://cdn.example.com/viewer-full.png';
      const thumbUrl = 'https://cdn.example.com/viewer-thumb.png';
      final originalReady = Completer<void>();
      const att = Attachment(
        attachmentId: 'ph1',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '1',
        filename: 'pic',
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: originalUrl,
        thumbnailUrl: thumbUrl,
        width: 800,
        height: 600,
        mediaKind: MediaKind.image,
      );

      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('orbixa_viewer_ph_');
        cache = DiskMediaCache(cacheDirectory: dir.path);
        await cache.putBytes(thumbUrl, _png1x1);
      });
      addTearDown(() {
        if (!originalReady.isCompleted) originalReady.complete();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final dio = Dio();
      dio.httpClientAdapter = _HoldThenPngAdapter(
        hold: originalReady.future,
        bytes: _png1x1,
      );
      final imageClient = AppPluginHttpClient(dio: dio, resolveDns: false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue(dir.path),
            diskMediaCacheProvider.overrideWithValue(cache),
            orbixaCachedImageHttpClientProvider.overrideWithValue(imageClient),
          ],
          child: const MaterialApp(home: MediaViewerScreen(attachments: [att])),
        ),
      );
      await _settleIo(tester);

      expect(find.byType(Image), findsWidgets);
      expect(await _cacheFile(tester, cache, originalUrl), isNull);

      originalReady.complete();
      await _settleIo(tester);
      expect(await _cacheFile(tester, cache, originalUrl), isNotNull);
    },
  );

  testWidgets(
    'OrbixaCachedImage caps decode size at DevicePerformance.maxDecodeEdge',
    (tester) async {
      late Directory dir;
      late DiskMediaCache cache;
      const imageUrl = 'https://cdn.example.com/huge.png';

      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('orbixa_decode_cap_');
        cache = DiskMediaCache(cacheDirectory: dir.path);
        await cache.putBytes(imageUrl, _png1x1);
      });
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue(dir.path),
            diskMediaCacheProvider.overrideWithValue(cache),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OrbixaCachedImage(
                url: imageUrl,
                width: 4000,
                errorWidget: Text('failed'),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      expect(find.text('failed'), findsNothing);
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<ResizeImage>());
      final resized = image.image as ResizeImage;
      expect(resized.width, DevicePerformance.current.maxDecodeEdge);
      expect(resized.height, isNull);
    },
  );

  testWidgets(
    'OrbixaCachedImage cancels an unfinished fetch when the tile leaves a list cache extent',
    (tester) async {
      late Directory dir;
      late DiskMediaCache cache;
      final adapter = _CancelAwareAdapter();

      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('orbixa_cancel_fetch_');
        cache = DiskMediaCache(cacheDirectory: dir.path);
      });
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final imageClient = AppPluginHttpClient(dio: dio, resolveDns: false);

      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue(dir.path),
            diskMediaCacheProvider.overrideWithValue(cache),
            orbixaCachedImageHttpClientProvider.overrideWithValue(imageClient),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ListView.builder(
                controller: controller,
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                itemExtent: 240,
                itemCount: 12,
                itemBuilder: (context, index) {
                  return OrbixaCachedImage(
                    url: 'https://cdn.example.com/tile-$index.png',
                    width: 240,
                    height: 240,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await _settleIo(tester);

      expect(adapter.requested, isNotEmpty);
      final firstUrl = adapter.requested.first;

      controller.jumpTo(2400);
      await tester.pump();
      await _settleIo(tester);

      expect(adapter.cancelled, contains(firstUrl));
      expect(await _cacheFile(tester, cache, firstUrl), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await _settleIo(tester);
    },
  );
}

class _HoldThenPngAdapter implements HttpClientAdapter {
  _HoldThenPngAdapter({required this.hold, required this.bytes});

  final Future<void> hold;
  final List<int> bytes;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await Future.any<void>([
      hold,
      if (cancelFuture != null)
        cancelFuture.then((_) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.cancel,
          );
        }),
    ]);
    return ResponseBody.fromBytes(
      bytes,
      200,
      headers: {
        Headers.contentTypeHeader: ['image/png'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _CancelAwareAdapter implements HttpClientAdapter {
  final List<String> requested = <String>[];
  final List<String> cancelled = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requested.add(url);
    final hold = Completer<ResponseBody>();
    if (cancelFuture != null) {
      unawaited(
        cancelFuture.then((_) {
          cancelled.add(url);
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
