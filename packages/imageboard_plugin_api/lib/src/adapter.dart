import 'package:imageboard_models/imageboard_models.dart';
import 'http_client.dart';

/// Result of probing a source URL for compatibility and health.
class SourceProbeResult {
  const SourceProbeResult({
    required this.isCompatible,
    required this.healthState,
    this.detectedTitle,
    this.detectedSoftware,
    this.message,
  });

  final bool isCompatible;
  final SourceHealthState healthState;
  final String? detectedTitle;
  final SourceSoftwareType? detectedSoftware;
  final String? message;
}

/// Paginated board listing response.
class BoardPage {
  const BoardPage({
    required this.pageNumber,
    required this.threads,
    required this.hasNextPage,
  });

  final int pageNumber;
  final List<Thread> threads;
  final bool hasNextPage;
}

/// Common read-only contract every imageboard plugin must implement.
abstract class ImageboardAdapter {
  Plugin get metadata;

  /// Checks if this adapter can handle [sourceBaseUrl].
  Future<SourceProbeResult> probeSource(
    Uri sourceBaseUrl,
    PluginHttpClient client,
  );

  /// Discovers all boards available on [source].
  Future<List<Board>> getBoards(
    ImageboardSource source,
    PluginHttpClient client,
  );

  /// Retrieves catalog threads for [board].
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  );

  /// Retrieves a specific page of threads for [board].
  Future<BoardPage> getBoardPage(
    ImageboardSource source,
    Board board,
    int page,
    PluginHttpClient client,
  );

  /// Retrieves a complete thread with all posts and attachments.
  Future<Thread> getThread(
    ImageboardSource source,
    Board board,
    String threadId,
    PluginHttpClient client,
  );

  /// Address of a thread's own web page, for sharing. With [postId] it points at
  /// that post where the site supports it.
  ///
  /// Null when the plugin doesn't know what the page is called, which hides the
  /// share button.
  Uri? threadPageUrl(
    ImageboardSource source,
    String boardId,
    String threadId, {
    String? postId,
  }) => null;

  /// Optional search within a board.
  Future<List<Thread>> searchBoard(
    ImageboardSource source,
    Board board,
    String query,
    PluginHttpClient client,
  ) async {
    final catalog = await getCatalog(source, board, client);
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return catalog;
    return catalog.where((thread) {
      final subj = (thread.subject ?? '').toLowerCase();
      final comment = thread.opPost.commentText.toLowerCase();
      return subj.contains(q) || comment.contains(q);
    }).toList();
  }
}

/// A page on the site at [baseUrl], without any sign-in or query it carries.
/// Null when [baseUrl] isn't a web address.
Uri? sitePageUrl(
  String baseUrl,
  List<String> pathSegments, {
  String? fragment,
}) {
  final base = Uri.tryParse(baseUrl);
  if (base == null ||
      base.host.isEmpty ||
      !(base.isScheme('https') || base.isScheme('http'))) {
    return null;
  }
  return Uri(
    scheme: base.scheme,
    host: base.host,
    port: base.hasPort ? base.port : null,
    pathSegments: pathSegments,
    fragment: fragment,
  );
}

/// Contract for external archive providers (e.g. Desuarchive / Fireden / custom).
abstract class ArchiveAdapter {
  Plugin get metadata;

  Future<bool> checkAvailability(Archive archive, PluginHttpClient client);

  Future<ArchiveSnapshot?> lookupThread(
    Archive archive,
    String sourceId,
    String boardId,
    String threadId,
    PluginHttpClient client,
  );
}
