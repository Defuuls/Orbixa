import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:test/test.dart';

/// Mock [PluginHttpClient] for deterministic plugin contract testing.
class MockPluginHttpClient implements PluginHttpClient {
  MockPluginHttpClient(this._routes);

  final Map<String, PluginHttpResponse> _routes;
  final List<Uri> requestedUris = <Uri>[];

  @override
  Future<PluginHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) async {
    requestedUris.add(url);
    final exact = _routes[url.toString()];
    if (exact != null) return exact;
    for (final entry in _routes.entries) {
      if (url.toString().endsWith(entry.key)) {
        return entry.value;
      }
    }
    return const PluginHttpResponse(statusCode: 404, body: 'Not Found');
  }

  @override
  Future<PluginHttpResponse> head(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
  }) => get(url, headers: headers);
}

/// Runs the universal compatibility contract suite against any [ImageboardAdapter].
void runImageboardAdapterContractTests({
  required String suiteName,
  required ImageboardAdapter Function() createAdapter,
  required ImageboardSource sampleSource,
  required Board sampleBoard,
  required String sampleThreadId,
  required PluginHttpClient Function() createMockClient,
}) {
  group('$suiteName Plugin Contract', () {
    test('declares valid plugin metadata and capabilities', () {
      final adapter = createAdapter();
      final meta = adapter.metadata;
      expect(meta.id, isNotEmpty);
      expect(meta.name, isNotEmpty);
      expect(meta.supportedDomains, isNotEmpty);
      expect(
        meta.capabilities,
        containsAll([
          PluginCapability.boardDiscovery,
          PluginCapability.catalogRetrieval,
          PluginCapability.threadRetrieval,
          PluginCapability.postParsing,
        ]),
      );
    });

    test('probes source compatibility', () async {
      final adapter = createAdapter();
      final client = createMockClient();
      final result = await adapter.probeSource(
        Uri.parse(sampleSource.baseUrl),
        client,
      );
      expect(result.isCompatible, isTrue);
      expect(
        result.healthState,
        isNot(SourceHealthState.permanentlyUnavailable),
      );
    });

    test('discovers boards scoped to source', () async {
      final adapter = createAdapter();
      final client = createMockClient();
      final boards = await adapter.getBoards(sampleSource, client);
      expect(boards, isNotEmpty);
      for (final b in boards) {
        expect(b.sourceId, sampleSource.id);
        expect(b.boardId, isNotEmpty);
      }
    });

    test('retrieves catalog threads with OP post', () async {
      final adapter = createAdapter();
      final client = createMockClient();
      final catalog = await adapter.getCatalog(
        sampleSource,
        sampleBoard,
        client,
      );
      expect(catalog, isNotEmpty);
      for (final thread in catalog) {
        expect(thread.sourceId, sampleSource.id);
        expect(thread.boardId, sampleBoard.boardId);
        expect(thread.threadId, isNotEmpty);
        expect(thread.opPost.scopedId, startsWith('${sampleSource.id}:'));
      }
    });

    test('retrieves paginated board page', () async {
      final adapter = createAdapter();
      final client = createMockClient();
      final page = await adapter.getBoardPage(
        sampleSource,
        sampleBoard,
        1,
        client,
      );
      expect(page.pageNumber, 1);
      expect(page.threads, isNotEmpty);
    });

    test('retrieves full thread with scoped posts and attachments', () async {
      final adapter = createAdapter();
      final client = createMockClient();
      final thread = await adapter.getThread(
        sampleSource,
        sampleBoard,
        sampleThreadId,
        client,
      );
      expect(thread.threadId, sampleThreadId);
      expect(thread.posts, isNotEmpty);
      expect(thread.posts.first.isOp, isTrue);
      for (final post in thread.posts) {
        expect(
          post.scopedId,
          '${sampleSource.id}:${sampleBoard.boardId}:$sampleThreadId:${post.postId}',
        );
        for (final att in post.attachments) {
          expect(att.attachmentId, isNotEmpty);
          expect(att.mediaUrl, startsWith('https://'));
        }
      }
    });
  });
}
