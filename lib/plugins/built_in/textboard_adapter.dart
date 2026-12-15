import 'dart:convert';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'html_utils.dart';

/// Read-only adapter for textboards (e.g., Kareha / Shitaraba / JSON textboard APIs).
class TextboardAdapter extends ImageboardAdapter {
  static const Plugin pluginMetadata = Plugin(
    id: 'builtin.textboard',
    name: 'Textboard Adapter',
    version: '1.0.0',
    description:
        'Read-only adapter for text-centric boards and discussion threads.',
    softwareType: SourceSoftwareType.textboard,
    supportedDomains: [PluginSecurityGuard.sourceHostScope],
    capabilities: {
      PluginCapability.boardDiscovery,
      PluginCapability.catalogRetrieval,
      PluginCapability.threadRetrieval,
      PluginCapability.postParsing,
      PluginCapability.pagination,
    },
  );

  @override
  Plugin get metadata => pluginMetadata;

  @override
  Future<SourceProbeResult> probeSource(
    Uri sourceBaseUrl,
    PluginHttpClient client,
  ) async {
    try {
      final resp = await client.get(
        sourceBaseUrl.replace(path: '/boards.json'),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic> && decoded['textboards'] is List) {
          return const SourceProbeResult(
            isCompatible: true,
            healthState: SourceHealthState.operational,
            detectedSoftware: SourceSoftwareType.textboard,
            detectedTitle: 'Textboard',
          );
        }
      }
      return const SourceProbeResult(
        isCompatible: false,
        healthState: SourceHealthState.unknown,
      );
    } catch (e) {
      return SourceProbeResult(
        isCompatible: false,
        healthState: SourceHealthState.temporarilyUnavailable,
        message: e.toString(),
      );
    }
  }

  @override
  Future<List<Board>> getBoards(
    ImageboardSource source,
    PluginHttpClient client,
  ) async {
    final resp = await client.get(
      Uri.parse(source.baseUrl).replace(path: '/boards.json'),
    );
    if (resp.statusCode != 200) {
      throw PluginException(
        'Failed to load textboard list',
        statusCode: resp.statusCode,
      );
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final list = (data['textboards'] as List?) ?? const [];
    return list.map((item) {
      final m = item as Map<String, dynamic>;
      return Board(
        sourceId: source.id,
        boardId: m['id'].toString(),
        title: (m['title'] as String?) ?? m['id'].toString(),
        description: (m['description'] as String?) ?? '',
      );
    }).toList();
  }

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) async {
    final resp = await client.get(
      Uri.parse(source.baseUrl).replace(path: '/${board.boardId}/threads.json'),
    );
    if (resp.statusCode != 200) {
      throw PluginException(
        'Failed to load textboard catalog',
        statusCode: resp.statusCode,
      );
    }
    final list = jsonDecode(resp.body) as List;
    return list.map((item) {
      final m = item as Map<String, dynamic>;
      final threadId = m['id'].toString();
      final body = PostHtmlUtils.htmlToPlainText((m['body'] as String?) ?? '');
      final op = Post(
        sourceId: source.id,
        boardId: board.boardId,
        threadId: threadId,
        postId: threadId,
        timestamp: DateTime.fromMillisecondsSinceEpoch(
          ((m['createdAt'] as num?)?.toInt() ?? 0) * 1000,
        ),
        author: (m['author'] as String?) ?? 'Anonymous',
        subject: m['subject'] as String?,
        commentText: body,
        isOp: true,
      );
      return Thread(
        sourceId: source.id,
        boardId: board.boardId,
        threadId: threadId,
        opPost: op,
        subject: op.subject,
        replyCount: (m['replyCount'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  @override
  Future<BoardPage> getBoardPage(
    ImageboardSource source,
    Board board,
    int page,
    PluginHttpClient client,
  ) async {
    final threads = await getCatalog(source, board, client);
    return BoardPage(pageNumber: page, threads: threads, hasNextPage: false);
  }

  @override
  Future<Thread> getThread(
    ImageboardSource source,
    Board board,
    String threadId,
    PluginHttpClient client,
  ) async {
    final resp = await client.get(
      Uri.parse(
        source.baseUrl,
      ).replace(path: '/${board.boardId}/thread/$threadId.json'),
    );
    if (resp.statusCode != 200) {
      throw PluginException(
        'Failed to load textboard thread $threadId',
        statusCode: resp.statusCode,
      );
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final rawPosts = (data['posts'] as List?) ?? const [];
    final posts = <Post>[];
    for (var i = 0; i < rawPosts.length; i++) {
      final m = rawPosts[i] as Map<String, dynamic>;
      final postId = (m['id'] ?? '$i').toString();
      final plain = PostHtmlUtils.htmlToPlainText((m['body'] as String?) ?? '');
      posts.add(
        Post(
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          postId: postId,
          timestamp: DateTime.fromMillisecondsSinceEpoch(
            ((m['createdAt'] as num?)?.toInt() ?? 0) * 1000,
          ),
          author: (m['author'] as String?) ?? 'Anonymous',
          subject: m['subject'] as String?,
          commentText: plain,
          replyToIds: PostHtmlUtils.extractReplyIds(plain),
          isOp: i == 0,
        ),
      );
    }
    return Thread(
      sourceId: source.id,
      boardId: board.boardId,
      threadId: threadId,
      opPost: posts.first,
      subject: data['subject'] as String? ?? posts.first.subject,
      replyCount: posts.length - 1,
      posts: posts,
    );
  }
}
