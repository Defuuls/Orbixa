import 'dart:convert';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../built_in/html_utils.dart';

/// Declarative configuration for a configuration-based imageboard adapter.
///
/// Allows extending Orbixa to custom JSON imageboard APIs without downloading
/// or executing arbitrary third-party code (Section 4.3).
class ConfigurationAdapterConfig {
  const ConfigurationAdapterConfig({
    required this.pluginId,
    required this.name,
    required this.domain,
    required this.boardsPath,
    required this.catalogPathTemplate,
    required this.threadPathTemplate,
    this.threadPageTemplate,
  });

  final String pluginId;
  final String name;
  final String domain;
  final String boardsPath;
  final String catalogPathTemplate;
  final String threadPathTemplate;

  /// Path of a thread's web page, such as `/{board}/thread/{thread}`. Without it
  /// threads can't be shared.
  final String? threadPageTemplate;

  factory ConfigurationAdapterConfig.fromJson(Map<String, dynamic> json) {
    return ConfigurationAdapterConfig(
      pluginId: json['pluginId'] as String,
      name: json['name'] as String,
      domain: json['domain'] as String,
      boardsPath: (json['boardsPath'] as String?) ?? '/boards.json',
      catalogPathTemplate:
          (json['catalogPathTemplate'] as String?) ?? '/{board}/catalog.json',
      threadPathTemplate:
          (json['threadPathTemplate'] as String?) ??
          '/{board}/thread/{thread}.json',
      threadPageTemplate: json['threadPageTemplate'] as String?,
    );
  }
}

/// Configuration-driven read-only imageboard adapter.
class ConfigDrivenAdapter extends ImageboardAdapter {
  ConfigDrivenAdapter(this.config);

  final ConfigurationAdapterConfig config;

  @override
  Plugin get metadata => Plugin(
    id: config.pluginId,
    name: config.name,
    version: '1.0.0',
    description: 'Configuration-driven adapter for ${config.domain}.',
    softwareType: SourceSoftwareType.customApi,
    supportedDomains: [config.domain],
    capabilities: const {
      PluginCapability.boardDiscovery,
      PluginCapability.catalogRetrieval,
      PluginCapability.threadRetrieval,
      PluginCapability.postParsing,
      PluginCapability.pagination,
    },
    isBuiltIn: false,
  );

  @override
  Future<SourceProbeResult> probeSource(
    Uri sourceBaseUrl,
    PluginHttpClient client,
  ) async {
    final response = await client.get(
      sourceBaseUrl.replace(path: config.boardsPath),
    );
    return SourceProbeResult(
      isCompatible: response.statusCode == 200,
      healthState: response.statusCode == 200
          ? SourceHealthState.operational
          : SourceHealthState.temporarilyUnavailable,
      detectedSoftware: SourceSoftwareType.customApi,
      detectedTitle: config.name,
    );
  }

  @override
  Future<List<Board>> getBoards(
    ImageboardSource source,
    PluginHttpClient client,
  ) async {
    final uri = Uri.parse(source.baseUrl).replace(path: config.boardsPath);
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load boards',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    final items = decoded is List
        ? decoded
        : (decoded is Map<String, dynamic>
              ? (decoded['boards'] as List? ?? const [])
              : const []);
    return items.map((e) {
      final m = e as Map<String, dynamic>;
      final id = (m['board'] ?? m['id'] ?? '').toString();
      return Board(
        sourceId: source.id,
        boardId: id,
        title: (m['title'] as String?) ?? id,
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
    final path = config.catalogPathTemplate.replaceAll(
      '{board}',
      board.boardId,
    );
    final uri = Uri.parse(source.baseUrl).replace(path: path);
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load catalog',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body) as List;
    return decoded.map((e) {
      final m = e as Map<String, dynamic>;
      final threadId = (m['no'] ?? m['id'] ?? '').toString();
      final comment = PostHtmlUtils.htmlToPlainText(
        (m['com'] as String?) ?? '',
      );
      final op = Post(
        sourceId: source.id,
        boardId: board.boardId,
        threadId: threadId,
        postId: threadId,
        timestamp: DateTime.now(),
        subject: m['sub'] as String?,
        commentText: comment,
        isOp: true,
      );
      return Thread(
        sourceId: source.id,
        boardId: board.boardId,
        threadId: threadId,
        opPost: op,
        subject: op.subject,
        replyCount: (m['replies'] as num?)?.toInt() ?? 0,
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
    final catalog = await getCatalog(source, board, client);
    return BoardPage(pageNumber: page, threads: catalog, hasNextPage: false);
  }

  @override
  Uri? threadPageUrl(
    ImageboardSource source,
    String boardId,
    String threadId, {
    String? postId,
  }) {
    final template = config.threadPageTemplate;
    if (template == null) return null;
    final path = template
        .replaceAll('{board}', boardId)
        .replaceAll('{thread}', threadId);
    return sitePageUrl(source.baseUrl, [
      for (final part in path.split('/'))
        if (part.isNotEmpty) part,
    ]);
  }

  @override
  Future<Thread> getThread(
    ImageboardSource source,
    Board board,
    String threadId,
    PluginHttpClient client,
  ) async {
    final path = config.threadPathTemplate
        .replaceAll('{board}', board.boardId)
        .replaceAll('{thread}', threadId);
    final uri = Uri.parse(source.baseUrl).replace(path: path);
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load thread',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final rawPosts = (decoded['posts'] as List?) ?? const [];
    final posts = <Post>[];
    for (var i = 0; i < rawPosts.length; i++) {
      final m = rawPosts[i] as Map<String, dynamic>;
      final postId = (m['no'] ?? m['id'] ?? '$i').toString();
      final comment = PostHtmlUtils.htmlToPlainText(
        (m['com'] as String?) ?? '',
      );
      posts.add(
        Post(
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          postId: postId,
          timestamp: DateTime.now(),
          subject: m['sub'] as String?,
          commentText: comment,
          isOp: i == 0,
        ),
      );
    }
    return Thread(
      sourceId: source.id,
      boardId: board.boardId,
      threadId: threadId,
      opPost: posts.first,
      subject: posts.first.subject,
      posts: posts,
    );
  }
}
