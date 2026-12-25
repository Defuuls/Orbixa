import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/core/networking/proxy_config.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/media/masonry_wall_pane.dart';
import 'package:orbixa/features/media/media_diff_viewer_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/settings/settings_screen.dart';
import 'package:orbixa/platform/platform_bridge.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/board_thread_service.dart';
import 'package:orbixa/services/contact_sheet_exporter.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _Fake404Adapter extends ImageboardAdapter {
  @override
  Plugin get metadata => const Plugin(
    id: 'fake404',
    name: 'Fake404',
    version: '1.0.0',
    description: 'test',
    softwareType: SourceSoftwareType.fourChan,
    supportedDomains: ['example.com'],
    capabilities: <PluginCapability>{},
  );

  @override
  Future<SourceProbeResult> probeSource(
    Uri sourceBaseUrl,
    PluginHttpClient client,
  ) async => const SourceProbeResult(
    isCompatible: true,
    healthState: SourceHealthState.operational,
  );

  @override
  Future<List<Board>> getBoards(
    ImageboardSource source,
    PluginHttpClient client,
  ) async => const [];

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) async => const [];

  @override
  Future<BoardPage> getBoardPage(
    ImageboardSource source,
    Board board,
    int page,
    PluginHttpClient client,
  ) async => BoardPage(pageNumber: page, threads: const [], hasNextPage: false);

  @override
  Future<Thread> getThread(
    ImageboardSource source,
    Board board,
    String threadId,
    PluginHttpClient client,
  ) async {
    throw const PluginException('Not found', statusCode: 404);
  }
}

void main() {
  group('Unified Roadmap Phase 3', () {
    test('SmartMediaCollection classifies wall media accurately', () {
      final now = DateTime(2026, 12, 16);
      final ultrawide = WallMediaEntry(
        id: '1',
        attachmentId: '1',
        sourceId: 'fourchan',
        boardId: 'wg',
        threadId: '10',
        postId: '10',
        filename: 'uw',
        extension: 'png',
        localPath: '/tmp/uw.png',
        mimeType: 'image/png',
        mediaKind: 'image',
        fileSizeBytes: 500000,
        width: 3440,
        height: 1440,
        createdAt: now,
      );
      final vertical = WallMediaEntry(
        id: '2',
        attachmentId: '2',
        sourceId: 'fourchan',
        boardId: 'wg',
        threadId: '10',
        postId: '11',
        filename: 'vert',
        extension: 'jpg',
        localPath: '/tmp/vert.jpg',
        mimeType: 'image/jpeg',
        mediaKind: 'image',
        fileSizeBytes: 400000,
        width: 1080,
        height: 2400,
        createdAt: now,
      );
      final clip = WallMediaEntry(
        id: '3',
        attachmentId: '3',
        sourceId: 'fourchan',
        boardId: 'wsg',
        threadId: '20',
        postId: '20',
        filename: 'loop',
        extension: 'webm',
        localPath: '/tmp/loop.webm',
        mimeType: 'video/webm',
        mediaKind: 'video',
        fileSizeBytes: 3000000,
        createdAt: now,
      );

      expect(
        matchesSmartCollection(
          ultrawide,
          SmartMediaCollection.ultrawideDesktop,
        ),
        isTrue,
      );
      expect(
        matchesSmartCollection(ultrawide, SmartMediaCollection.mobileVerticals),
        isFalse,
      );
      expect(
        matchesSmartCollection(vertical, SmartMediaCollection.mobileVerticals),
        isTrue,
      );
      expect(
        matchesSmartCollection(clip, SmartMediaCollection.loopingClips),
        isTrue,
      );
      expect(
        matchesSmartCollection(clip, SmartMediaCollection.highResOriginals),
        isTrue,
      );
    });

    test('ContactSheetExporter renders a valid PNG file locally', () async {
      final dir = Directory.systemTemp.createTempSync('orbixa_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final outPath = p.join(dir.path, 'sheet.png');

      final entry = WallMediaEntry(
        id: '1',
        attachmentId: '1',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '1',
        filename: 'sample',
        extension: 'png',
        localPath: p.join(dir.path, 'missing.png'),
        mimeType: 'image/png',
        mediaKind: 'image',
        fileSizeBytes: 1024,
        createdAt: DateTime(2026, 12, 16),
      );

      final outFile = await ContactSheetExporter.exportPng(
        entries: [entry],
        outputPath: outPath,
        includeFilenames: true,
        includeTimestamps: true,
      );
      expect(outFile.existsSync(), isTrue);
      final bytes = outFile.readAsBytesSync();
      // PNG magic header
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    });

    test(
      'BoardThreadService recovers 404 thread via archive fallback chain',
      () async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        final registry = PluginRegistry()..registerAdapter(_Fake404Adapter());
        const source = ImageboardSource(
          id: 's1',
          name: 'S1',
          baseUrl: 'https://example.com',
          softwareType: SourceSoftwareType.fourChan,
          pluginId: 'fake404',
        );
        const board = Board(sourceId: 's1', boardId: 'g', title: 'Tech');
        final fallbackThread = Thread(
          sourceId: 's1',
          boardId: 'g',
          threadId: '42',
          subject: 'Recovered from Archive',
          replyCount: 0,
          opPost: Post(
            sourceId: 's1',
            boardId: 'g',
            threadId: '42',
            postId: '42',
            timestamp: DateTime(2026, 12, 16),
            isOp: true,
          ),
        );

        final attempted = <String>[];
        final svc = BoardThreadService(
          database: db,
          registry: registry,
          archiveFallbackUrls: () => const [
            'https://desuarchive.org',
            'https://archive.4plebs.org',
          ],
          fallbackThreadLoader: (src, b, tid, archiveUrl) async {
            attempted.add(archiveUrl);
            if (archiveUrl.contains('4plebs')) return fallbackThread;
            return null;
          },
        );

        final res = await svc.loadThreadWithMeta(source, board, '42');
        expect(res.data.subject, 'Recovered from Archive');
        expect(attempted, [
          'https://desuarchive.org',
          'https://archive.4plebs.org',
        ]);
      },
    );

    test('configureDioProxy attaches proxy configuration cleanly', () {
      final dio = Dio();
      configureDioProxy(
        dio,
        enabled: true,
        type: 'socks5',
        host: '127.0.0.1',
        port: 1080,
      );
      expect(dio.httpClientAdapter, isNotNull);
    });

    testWidgets('MediaDiffViewerScreen toggles between Slider and Sync Pan', (
      tester,
    ) async {
      const left = Attachment(
        attachmentId: '1',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '1',
        filename: 'before',
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: 'https://i.4cdn.org/g/1.png',
        mediaKind: MediaKind.image,
      );
      const right = Attachment(
        attachmentId: '2',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '2',
        filename: 'after',
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: 'https://i.4cdn.org/g/2.png',
        mediaKind: MediaKind.image,
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: OrbixaTheme.dark(),
            home: const MediaDiffViewerScreen(left: left, right: right),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Side-by-Side Diff'), findsOneWidget);
      expect(find.text('Slider'), findsOneWidget);
      expect(find.text('Sync Pan'), findsOneWidget);

      await tester.tap(find.text('Sync Pan'));
      await tester.pump();
      expect(find.text('A: before.png'), findsOneWidget);
      expect(find.text('B: after.png'), findsOneWidget);
    });

    testWidgets('CatalogPane persists per-board layout profile', (
      tester,
    ) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      const board = Board(sourceId: 'fourchan', boardId: 'wg', title: 'Walls');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            catalogProvider.overrideWith((_, _) async => const []),
          ],
          child: MaterialApp(
            theme: OrbixaTheme.dark(),
            home: Consumer(
              builder: (context, ref, _) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (ref.read(selectedBoardProvider) == null) {
                    ref.read(selectedBoardProvider.notifier).state = board;
                  }
                });
                return const Scaffold(body: SelectedCatalogPane());
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byTooltip('Switch to Media Grid View'));
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(CatalogPane)),
      );
      expect(
        container.read(boardLayoutProfilesProvider)[board.scopedId],
        'masonry',
      );
    });

    testWidgets(
      'SettingsScreen filters sections via Search Settings and resets',
      (tester) async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: OrbixaTheme.dark(),
              home: const Scaffold(body: SettingsScreen()),
            ),
          ),
        );
        await tester.pump();

        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Search settings (proxy, playback, keybindings, fallback...)',
          ),
          'proxy',
        );
        await tester.pump();

        await tester.scrollUntilVisible(
          find.text('Network, Proxy & Fallback Archives'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Network, Proxy & Fallback Archives'), findsOneWidget);
        expect(
          find.text('Playback, Keybindings & Swipe Gestures'),
          findsNothing,
        );
      },
    );

    testWidgets('SettingsScreen remaps custom desktop keybindings via dialog', (
      tester,
    ) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: OrbixaTheme.dark(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Playback'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Custom Desktop Keybindings'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Custom Desktop Keybindings'));
      await tester.pump();
      await tester.tap(find.text('Custom Desktop Keybindings'));
      await tester.pumpAndSettle();

      expect(find.text('Remap Keyboard Shortcuts'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'nextPost'), 'n');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen).last),
      );
      expect(container.read(customKeybindingsProvider)['nextPost'], 'n');
    });

    testWidgets(
      'CatalogPane swipe-left action hides thread in compact list mode',
      (tester) async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        const board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Tech');
        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '777',
          subject: 'Swipeable Thread',
          replyCount: 5,
          opPost: Post(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '777',
            postId: '777',
            timestamp: DateTime(2026, 12, 16),
            isOp: true,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              catalogProvider.overrideWith((_, _) async => [thread]),
            ],
            child: MaterialApp(
              theme: OrbixaTheme.dark(),
              home: Consumer(
                builder: (context, ref, _) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (ref.read(selectedBoardProvider) == null) {
                      ref.read(selectedBoardProvider.notifier).state = board;
                      ref.read(catalogViewModeProvider.notifier).state =
                          CatalogViewMode.compactList;
                      ref.read(catalogSwipeLeftActionProvider.notifier).state =
                          'hide';
                    }
                  });
                  return const Scaffold(body: SelectedCatalogPane());
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('Swipeable Thread'), findsOneWidget);
        await tester.fling(
          find.text('Swipeable Thread'),
          const Offset(-400, 0),
          1000,
        );
        await tester.pumpAndSettle();

        expect(find.text('Swipeable Thread'), findsNothing);
      },
    );

    testWidgets('SettingsScreen hides Archives/Vault until archivesEnabled', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            theme: OrbixaTheme.dark(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Archives & Backup'), findsNothing);
      expect(find.text('Portable Vault Backup'), findsNothing);
      expect(find.text('Auto-Archive Watched Threads'), findsNothing);

      // Search must not surface gated archive controls either.
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Search settings (proxy, playback, keybindings, fallback...)',
        ),
        'vault',
      );
      await tester.pump();
      expect(find.text('Portable Vault Backup'), findsNothing);
      expect(find.text('Auto-Archive Watched Threads'), findsNothing);
    });

    testWidgets(
      'SettingsScreen shows Sources hub, Archives when enabled, and proxy honesty',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        SharedPreferences.setMockInitialValues({
          'orbixa_archives_enabled': true,
          'orbixa_proxy_enabled': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              sharedPreferencesProvider.overrideWithValue(prefs),
            ],
            child: MaterialApp(
              theme: OrbixaTheme.dark(),
              home: const Scaffold(body: SettingsScreen()),
            ),
          ),
        );
        await tester.pump();

        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Search settings (proxy, playback, keybindings, fallback...)',
          ),
          'proxy',
        );
        await tester.pump();

        // The results are longer than the screen.
        await tester.drag(find.byType(ListView).first, const Offset(0, -400));
        await tester.pump();
        expect(
          find.textContaining('DNS pinning skipped; this proxy is trusted'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'API and downloads use this proxy instead of DNS-pinned sockets',
          ),
          findsOneWidget,
        );

        await tester.drag(find.byType(ListView).first, const Offset(0, 400));
        await tester.pump();
        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Search settings (proxy, playback, keybindings, fallback...)',
          ),
          '',
        );
        await tester.pump();

        final hubScrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('Archives & Backup'),
          300,
          scrollable: hubScrollable,
        );
        await tester.tap(find.text('Archives & Backup'));
        await tester.pumpAndSettle();
        expect(find.text('Portable Vault Backup'), findsOneWidget);
        expect(find.text('Auto-Archive Watched Threads'), findsOneWidget);
        expect(find.textContaining('Vault JSON file'), findsOneWidget);
        expect(
          find.text(
            PlatformBridge.prefersSaveDialogForTextExport ? 'Save' : 'Share',
          ),
          findsWidgets,
        );
        expect(find.text('Import'), findsWidgets);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Sources'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Sources'));
        await tester.pumpAndSettle();
        expect(find.text('Add Manual HTTPS Source'), findsOneWidget);
        expect(find.text('Sync from imageboards.net'), findsOneWidget);
      },
    );

    testWidgets('Settings hub lists destinations and opens Privacy', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: OrbixaTheme.dark(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Destinations'), findsOneWidget);
      expect(find.text('Privacy'), findsOneWidget);
      expect(find.text('Network'), findsOneWidget);
      expect(find.text('Sources'), findsOneWidget);
      expect(find.text('Playback'), findsOneWidget);
      expect(find.text('About'), findsOneWidget);
      expect(find.text('Archives & Backup'), findsNothing);

      await tester.tap(find.text('Privacy'));
      await tester.pumpAndSettle();
      expect(find.text('Safety'), findsOneWidget);
      expect(find.text('Storage'), findsOneWidget);
      expect(find.text('Browser'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Discretion & Filtering'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Discretion & Filtering'), findsOneWidget);
    });

    testWidgets(
      'Portable Vault Save/Share and Import use PlatformBridge files',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        SharedPreferences.setMockInitialValues({
          'orbixa_archives_enabled': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final bridge = _FakeVaultPlatformBridge(
          exportResult: TextFileExportResult.saved,
          importJson: '''
{
  "vaultVersion": 1,
  "preferences": {},
  "favorites": [
    {
      "id": "fourchan:g",
      "kind": "board",
      "sourceId": "fourchan",
      "boardId": "g",
      "title": "Technology",
      "createdAt": "2026-12-21T00:00:00.000Z"
    }
  ],
  "snapshots": []
}
''',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              sharedPreferencesProvider.overrideWithValue(prefs),
              platformBridgeProvider.overrideWithValue(bridge),
            ],
            child: MaterialApp(
              theme: OrbixaTheme.dark(),
              home: const Scaffold(body: SettingsScreen()),
            ),
          ),
        );
        await tester.pump();

        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Search settings (proxy, playback, keybindings, fallback...)',
          ),
          'vault',
        );
        await tester.pumpAndSettle();

        final exportLabel = PlatformBridge.prefersSaveDialogForTextExport
            ? 'Save'
            : 'Share';
        final exportButton = find.widgetWithText(TextButton, exportLabel);
        expect(exportButton, findsOneWidget);
        await tester.ensureVisible(exportButton);
        await tester.tap(exportButton);
        await tester.pumpAndSettle();
        expect(bridge.exportCalls, 1);
        expect(find.text('Portable Vault saved to file.'), findsOneWidget);

        // Dismiss the export snackbar so it does not intercept the Import tap.
        ScaffoldMessenger.of(
          tester.element(find.byType(SettingsScreen)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        final importButton = find.widgetWithText(TextButton, 'Import');
        expect(importButton, findsOneWidget);
        await tester.ensureVisible(importButton);
        await tester.tap(importButton);
        await tester.pumpAndSettle();
        expect(bridge.importCalls, 1);
        expect(db.getFavorites(), hasLength(1));
        expect(
          find.textContaining('Imported 1 bookmarks and stars'),
          findsOneWidget,
        );
      },
    );
  });
}

class _FakeVaultPlatformBridge extends PlatformBridge {
  _FakeVaultPlatformBridge({
    required this.exportResult,
    required this.importJson,
  });

  final TextFileExportResult exportResult;
  final String importJson;
  int exportCalls = 0;
  int importCalls = 0;

  @override
  Future<TextFileExportResult> exportTextFile({
    required String filename,
    required String contents,
    String mimeType = 'application/json',
  }) async {
    exportCalls++;
    expect(filename, startsWith('orbixa-vault-'));
    expect(filename, endsWith('.json'));
    expect(contents, contains('"vaultVersion"'));
    return exportResult;
  }

  @override
  Future<String?> importTextFile({
    String mimeType = 'application/json',
    List<String> extensions = const ['json'],
  }) async {
    importCalls++;
    return importJson;
  }
}
