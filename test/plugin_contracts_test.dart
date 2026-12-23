import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:imageboard_testing/imageboard_testing.dart';
import 'package:orbixa/features/discovery/discovery_service.dart';
import 'package:orbixa/plugins/built_in/foolfuuka_archive_adapter.dart';
import 'package:orbixa/plugins/built_in/fourchan_adapter.dart';
import 'package:orbixa/plugins/built_in/futaba_adapter.dart';
import 'package:orbixa/plugins/built_in/lynxchan_adapter.dart';
import 'package:orbixa/plugins/built_in/textboard_adapter.dart';
import 'package:orbixa/plugins/built_in/vichan_adapter.dart';
import 'package:orbixa/plugins/configuration/config_adapter.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';

void main() {
  // 1. 4chan Adapter Contract
  runImageboardAdapterContractTests(
    suiteName: 'FourChanAdapter',
    createAdapter: FourChanAdapter.new,
    sampleSource: const ImageboardSource(
      id: 'fourchan',
      name: '4chan',
      baseUrl: 'https://a.4cdn.org',
      softwareType: SourceSoftwareType.fourChan,
      pluginId: 'builtin.fourchan',
    ),
    sampleBoard: const Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
    ),
    sampleThreadId: '1001',
    createMockClient: () => MockPluginHttpClient({
      'https://a.4cdn.org/boards.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'boards': [
            {'board': 'g', 'title': 'Technology', 'ws_board': 1, 'pages': 10},
          ],
        }),
      ),
      'https://a.4cdn.org/g/catalog.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode([
          {
            'page': 1,
            'threads': [
              {
                'no': 1001,
                'sub': 'Flutter & Dart',
                'com': 'Hello &gt;world',
                'time': 1700000000,
                'replies': 1,
                'images': 1,
                'tim': 99999,
                'ext': '.png',
                'filename': 'compass',
                'fsize': 4096,
              },
            ],
          },
        ]),
      ),
      'https://a.4cdn.org/g/1.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'threads': [
            {
              'posts': [
                {
                  'no': 1001,
                  'sub': 'Flutter & Dart',
                  'com': 'OP',
                  'time': 1700000000,
                },
              ],
            },
          ],
        }),
      ),
      'https://a.4cdn.org/g/thread/1001.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'posts': [
            {
              'no': 1001,
              'sub': 'Flutter & Dart',
              'com': 'OP post',
              'time': 1700000000,
              'tim': 99999,
              'ext': '.png',
              'filename': 'compass',
            },
            {'no': 1002, 'com': '&gt;&gt;1001 Nice!', 'time': 1700000060},
          ],
        }),
      ),
    }),
  );

  // 2. Vichan Adapter Contract
  runImageboardAdapterContractTests(
    suiteName: 'VichanAdapter',
    createAdapter: VichanAdapter.new,
    sampleSource: const ImageboardSource(
      id: 'vichan_test',
      name: 'Vichan Test',
      baseUrl: 'https://example-vichan.org',
      softwareType: SourceSoftwareType.vichan,
      pluginId: 'builtin.vichan',
    ),
    sampleBoard: const Board(
      sourceId: 'vichan_test',
      boardId: 'tech',
      title: 'Tech',
    ),
    sampleThreadId: '2001',
    createMockClient: () => MockPluginHttpClient({
      'https://example-vichan.org/boards.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode([
          {'uri': 'tech', 'title': 'Tech', 'sfw': true},
        ]),
      ),
      'https://example-vichan.org/tech/catalog.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode([
          {
            'page': 0,
            'threads': [
              {
                'no': 2001,
                'sub': 'Vichan OP',
                'com': 'Test',
                'time': 1700000000,
              },
            ],
          },
        ]),
      ),
      'https://example-vichan.org/tech/0.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'threads': [
            {
              'posts': [
                {'no': 2001, 'com': 'Page 1 OP', 'time': 1700000000},
              ],
            },
          ],
        }),
      ),
      'https://example-vichan.org/tech/res/2001.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'posts': [
            {'no': 2001, 'com': 'OP', 'time': 1700000000},
            {'no': 2002, 'com': '&gt;&gt;2001 Reply', 'time': 1700000010},
          ],
        }),
      ),
    }),
  );

  // 3. Lynxchan Adapter Contract
  runImageboardAdapterContractTests(
    suiteName: 'LynxchanAdapter',
    createAdapter: LynxchanAdapter.new,
    sampleSource: const ImageboardSource(
      id: 'lynx_test',
      name: 'Lynx Test',
      baseUrl: 'https://example-lynx.org',
      softwareType: SourceSoftwareType.lynxchan,
      pluginId: 'builtin.lynxchan',
    ),
    sampleBoard: const Board(
      sourceId: 'lynx_test',
      boardId: 'b',
      title: 'Random',
    ),
    sampleThreadId: '3001',
    createMockClient: () => MockPluginHttpClient({
      'https://example-lynx.org/boards.js?json=1': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'boards': [
            {'boardUri': 'b', 'boardName': 'Random'},
          ],
        }),
      ),
      'https://example-lynx.org/b/catalog.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode([
          {'threadId': 3001, 'subject': 'Lynx OP', 'message': 'Hello'},
        ]),
      ),
      'https://example-lynx.org/b/1.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'pageCount': 2,
          'threads': [
            {'threadId': 3001, 'message': 'Hello'},
          ],
        }),
      ),
      'https://example-lynx.org/b/res/3001.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'threadId': 3001,
          'message': 'OP',
          'files': [
            {
              'originalName': 'pic.jpg',
              'mime': 'image/jpeg',
              'path': '/.media/abc.jpg',
              'thumb': '/.media/t_abc.jpg',
              'size': 1234,
            },
          ],
          'posts': [
            {'postId': 3002, 'message': 'Reply'},
          ],
        }),
      ),
    }),
  );

  // 4. Configuration-driven Adapter & External Archive Adapter
  test('FoolFuukaArchiveAdapter parses historical thread snapshot', () async {
    final adapter = FoolFuukaArchiveAdapter();
    final client = MockPluginHttpClient({
      'https://archive.example.org/_/api/chan/thread/?board=g&num=555':
          PluginHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              '555': {
                'op': {
                  'num': '555',
                  'title': 'Archived Thread',
                  'comment': 'Preserved OP',
                  'timestamp': 1700000000,
                },
                'posts': {
                  '556': {
                    'num': '556',
                    'comment': 'Preserved reply',
                    'timestamp': 1700000010,
                  },
                },
              },
            }),
          ),
    });

    final snap = await adapter.lookupThread(
      const Archive(
        id: 'desu',
        name: 'Desuarchive',
        baseUrl: 'https://archive.example.org',
      ),
      'fourchan',
      'g',
      '555',
      client,
    );

    expect(snap, isNotNull);
    expect(snap!.postCount, 2);
    expect(snap.title, 'Archived Thread');
  });

  group('thread page address', () {
    ImageboardSource site(String baseUrl) => ImageboardSource(
      id: 'site',
      name: 'Site',
      baseUrl: baseUrl,
      softwareType: SourceSoftwareType.vichan,
      pluginId: 'any',
    );
    String? address(
      ImageboardAdapter adapter,
      String baseUrl, {
      String? post,
    }) => adapter
        .threadPageUrl(site(baseUrl), 'g', '100', postId: post)
        ?.toString();

    test('4chan', () {
      final adapter = FourChanAdapter();
      for (final base in ['https://a.4cdn.org', 'https://boards.4chan.org/']) {
        expect(address(adapter, base), 'https://boards.4chan.org/g/thread/100');
        expect(
          address(adapter, base, post: '105'),
          'https://boards.4chan.org/g/thread/100#p105',
        );
      }
      expect(address(adapter, 'https://other.example'), isNull);
      expect(address(adapter, 'https://not4chan.org'), isNull);
    });

    test('vichan and LynxChan', () {
      for (final adapter in [VichanAdapter(), LynxchanAdapter()]) {
        expect(
          address(adapter, 'https://chan.example/'),
          'https://chan.example/g/res/100.html',
        );
        expect(
          address(adapter, 'https://chan.example:8443', post: '105'),
          'https://chan.example:8443/g/res/100.html#105',
        );
      }
    });

    test('Futaba has no address for a single post', () {
      expect(
        address(FutabaAdapter(), 'https://may.2chan.net', post: '105'),
        'https://may.2chan.net/g/res/100.htm',
      );
    });

    test('unknown for textboards', () {
      expect(address(TextboardAdapter(), 'https://text.example'), isNull);
    });

    test('a configured plugin needs a page template', () {
      ConfigDrivenAdapter adapter(String? template) => ConfigDrivenAdapter(
        ConfigurationAdapterConfig.fromJson({
          'pluginId': 'custom.demo',
          'name': 'Demo Board',
          'domain': 'demo.example.org',
          'threadPageTemplate': ?template,
        }),
      );
      const base = 'https://demo.example.org';
      expect(address(adapter(null), base), isNull);
      expect(address(adapter('/{board}/t/{thread}'), base), '$base/g/t/100');
    });

    test('never carries a password, a query or odd characters', () {
      expect(
        sitePageUrl('https://me:secret@chan.example/?key=1', [
          'a b',
          '../x',
        ]).toString(),
        'https://chan.example/a%20b/..%2Fx',
      );
      for (final base in ['', 'chan.example', 'file:///etc', 'ftp://a.b']) {
        expect(sitePageUrl(base, ['g']), isNull, reason: base);
      }
    });
  });

  test('ConfigDrivenAdapter parses custom JSON endpoints', () async {
    final adapter = ConfigDrivenAdapter(
      ConfigurationAdapterConfig.fromJson({
        'pluginId': 'custom.demo',
        'name': 'Demo Board',
        'domain': 'demo.example.org',
      }),
    );
    expect(adapter.metadata.isBuiltIn, isFalse);
    expect(adapter.metadata.supportedDomains, ['demo.example.org']);
  });

  test(
    'DiscoveryService syncs compatible HTTPS sources from imageboards.net',
    () async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final registry = PluginRegistry()
        ..registerAdapter(VichanAdapter())
        ..registerAdapter(LynxchanAdapter())
        ..registerAdapter(FutabaAdapter());
      final discovery = DiscoveryService(database: db, registry: registry);

      final mockClient = MockPluginHttpClient({
        'https://imageboards.net/': const PluginHttpResponse(
          statusCode: 200,
          body: '''
          <h5 class="card-title mb-0">39chan</h5>
          <a href="https://39chan.moe/" target="_blank" class="link-light">https://39chan.moe/</a>
          <span class="badge"><i class="bi bi-cpu"></i> vichan</span>

          <h5 class="card-title mb-0">BBW-Chan</h5>
          <a href="https://bbw-chan.link/" target="_blank" class="link-light">https://bbw-chan.link/</a>
          <span class="badge"><i class="bi bi-cpu"></i> LynxChan</span>

          <h5 class="card-title mb-0">Insecure</h5>
          <a href="http://insecure.example/" target="_blank" class="link-light">http://insecure.example/</a>
          <span class="badge"><i class="bi bi-cpu"></i> vichan</span>

          <h5 class="card-title mb-0">LocalSSRF</h5>
          <a href="https://127.0.0.1/" target="_blank" class="link-light">https://127.0.0.1/</a>
          <span class="badge"><i class="bi bi-cpu"></i> vichan</span>
        ''',
        ),
      });

      final result = await discovery.syncFromImageboardsNet(client: mockClient);
      expect(result.addedCount, 2);
      expect(
        result.sources.map((s) => s.baseUrl),
        containsAll(['https://39chan.moe', 'https://bbw-chan.link']),
      );
      expect(
        result.sources.any(
          (s) =>
              s.baseUrl.contains('insecure') || s.baseUrl.contains('127.0.0.1'),
        ),
        isFalse,
      );
    },
  );

  test(
    'FutabaAdapter parses single-quoted HTML catalog and /b/futaba.htm probe',
    () async {
      final adapter = FutabaAdapter();
      const source = ImageboardSource(
        id: 'futaba_2chan',
        name: '2chan',
        baseUrl: 'https://may.2chan.net',
        softwareType: SourceSoftwareType.futaba,
        pluginId: 'builtin.futaba',
      );
      const board = Board(sourceId: 'futaba_2chan', boardId: 'b', title: 'b');
      final client = MockPluginHttpClient({
        'https://may.2chan.net/futaba.htm': const PluginHttpResponse(
          statusCode: 404,
          body: 'Not Found',
        ),
        'https://may.2chan.net/b/futaba.htm': const PluginHttpResponse(
          statusCode: 200,
          body: '<html>futaba res/</html>',
        ),
        'https://may.2chan.net/b/futaba.php?mode=cat': const PluginHttpResponse(
          statusCode: 200,
          body:
              "<a href='res/1453138448.htm' target='_blank'><img src='/b/cat/1453138448s.jpg' border=0><br>Single quote thread</a>",
        ),
      });

      final probe = await adapter.probeSource(
        Uri.parse(source.baseUrl),
        client,
      );
      expect(probe.isCompatible, isTrue);

      final threads = await adapter.getCatalog(source, board, client);
      expect(threads, hasLength(1));
      expect(threads.first.threadId, '1453138448');
      expect(
        threads.first.opPost.attachments.first.thumbnailUrl,
        'https://may.2chan.net/b/cat/1453138448s.jpg',
      );
    },
  );

  // 5. Futaba Adapter Contract
  runImageboardAdapterContractTests(
    suiteName: 'FutabaAdapter',
    createAdapter: FutabaAdapter.new,
    sampleSource: const ImageboardSource(
      id: 'futaba_test',
      name: 'Futaba Test',
      baseUrl: 'https://example-futaba.org',
      softwareType: SourceSoftwareType.futaba,
      pluginId: 'builtin.futaba',
    ),
    sampleBoard: const Board(
      sourceId: 'futaba_test',
      boardId: 'b',
      title: 'Random',
    ),
    sampleThreadId: '4001',
    createMockClient: () => MockPluginHttpClient({
      'https://example-futaba.org/futaba.htm': const PluginHttpResponse(
        statusCode: 200,
        body: '<html>futaba res/</html>',
      ),
      'https://example-futaba.org/bbsmenu.html': const PluginHttpResponse(
        statusCode: 200,
        body: '<a href="https://example-futaba.org/b/">Random</a>',
      ),
      'https://example-futaba.org/b/futaba.php?mode=cat':
          const PluginHttpResponse(
            statusCode: 200,
            body:
                '<a href="res/4001.htm"><img src="thumb/4001s.jpg">Futaba OP</a>',
          ),
      'https://example-futaba.org/b/res/4001.htm': const PluginHttpResponse(
        statusCode: 200,
        body:
            'No.4001<blockquote>OP</blockquote> No.4002<blockquote>&gt;&gt;4001 Reply</blockquote>',
      ),
    }),
  );

  // 6. Textboard Adapter Contract
  runImageboardAdapterContractTests(
    suiteName: 'TextboardAdapter',
    createAdapter: TextboardAdapter.new,
    sampleSource: const ImageboardSource(
      id: 'text_test',
      name: 'Textboard Test',
      baseUrl: 'https://example-text.org',
      softwareType: SourceSoftwareType.textboard,
      pluginId: 'builtin.textboard',
    ),
    sampleBoard: const Board(
      sourceId: 'text_test',
      boardId: 'prog',
      title: 'Programming',
    ),
    sampleThreadId: '5001',
    createMockClient: () => MockPluginHttpClient({
      'https://example-text.org/boards.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'textboards': [
            {'id': 'prog', 'title': 'Programming'},
          ],
        }),
      ),
      'https://example-text.org/prog/threads.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode([
          {
            'id': '5001',
            'subject': 'Compilers',
            'body': 'Hello',
            'replyCount': 1,
          },
        ]),
      ),
      'https://example-text.org/prog/thread/5001.json': PluginHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'subject': 'Compilers',
          'posts': [
            {'id': '5001', 'body': 'OP'},
            {'id': '5002', 'body': '>>5001 Agreed'},
          ],
        }),
      ),
    }),
  );

  test(
    'DiscoveryService.registerManualSource rejects incompatible URLs',
    () async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final registry = PluginRegistry()..registerAdapter(FourChanAdapter());
      final discovery = DiscoveryService(
        database: db,
        registry: registry,
        clientFactory: (_, _) => MockPluginHttpClient({
          'https://not-an-imageboard.example/boards.json':
              const PluginHttpResponse(statusCode: 404, body: 'Not Found'),
        }),
      );

      await expectLater(
        discovery.registerManualSource('https://not-an-imageboard.example'),
        throwsA(isA<PluginException>()),
      );
    },
  );
}
