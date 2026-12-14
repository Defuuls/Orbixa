import 'dart:convert';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:sqlite3/sqlite3.dart';
import 'schema.dart';

/// Search hit returned from SQLite FTS5 `search_index`.
class SearchHit {
  const SearchHit({
    required this.scopedId,
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.postId,
    required this.subject,
    required this.author,
    required this.snippet,
  });

  final String scopedId;
  final String sourceId;
  final String boardId;
  final String threadId;
  final String postId;
  final String subject;
  final String author;
  final String snippet;
}

/// Persistent SQLite + FTS5 database for Orbixa.
class OrbixaDatabase {
  OrbixaDatabase._(this._db);

  final Database _db;

  factory OrbixaDatabase.openFile(String path) {
    final db = sqlite3.open(path);
    OrbixaSchema.migrate(db);
    return OrbixaDatabase._(db);
  }

  factory OrbixaDatabase.openInMemory() {
    final db = sqlite3.openInMemory();
    OrbixaSchema.migrate(db);
    return OrbixaDatabase._(db);
  }

  void close() => _db.dispose();

  // --- Sources ---

  void upsertSource(ImageboardSource source) {
    _db.execute(
      '''
      INSERT INTO sources (
        id, name, base_url, software_type, plugin_id, capabilities,
        health_state, last_verified_at, supports_archives, requires_auth, is_enabled
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        base_url = excluded.base_url,
        software_type = excluded.software_type,
        plugin_id = excluded.plugin_id,
        capabilities = excluded.capabilities,
        health_state = excluded.health_state,
        last_verified_at = excluded.last_verified_at,
        supports_archives = excluded.supports_archives,
        requires_auth = excluded.requires_auth,
        is_enabled = excluded.is_enabled;
      ''',
      [
        source.id,
        source.name,
        source.baseUrl,
        source.softwareType.name,
        source.pluginId,
        source.capabilities.map((c) => c.name).join(','),
        source.healthState.name,
        source.lastVerifiedAt?.millisecondsSinceEpoch,
        source.supportsArchives ? 1 : 0,
        source.requiresAuth ? 1 : 0,
        source.isEnabled ? 1 : 0,
      ],
    );
  }

  List<ImageboardSource> getSources() {
    final rows = _db.select('SELECT * FROM sources ORDER BY name ASC;');
    return rows.map(_rowToSource).toList();
  }

  void deleteSource(String id) {
    _db.execute('DELETE FROM sources WHERE id = ?;', [id]);
  }

  // --- Boards ---

  void upsertBoards(List<Board> boards) {
    final stmt = _db.prepare('''
      INSERT INTO boards (
        scoped_id, source_id, board_id, title, description, is_nsfw,
        pages, threads_per_page, supports_catalog, supports_archive
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(scoped_id) DO UPDATE SET
        title = excluded.title,
        description = excluded.description,
        is_nsfw = excluded.is_nsfw,
        pages = excluded.pages,
        threads_per_page = excluded.threads_per_page,
        supports_catalog = excluded.supports_catalog,
        supports_archive = excluded.supports_archive;
    ''');
    try {
      for (final b in boards) {
        stmt.execute([
          b.scopedId,
          b.sourceId,
          b.boardId,
          b.title,
          b.description,
          b.isNsfw ? 1 : 0,
          b.pages,
          b.threadsPerPage,
          b.supportsCatalog ? 1 : 0,
          b.supportsArchive ? 1 : 0,
        ]);
      }
    } finally {
      stmt.dispose();
    }
  }

  List<Board> getBoardsForSource(String sourceId) {
    final rows = _db.select(
      'SELECT * FROM boards WHERE source_id = ? ORDER BY board_id ASC;',
      [sourceId],
    );
    return rows
        .map(
          (r) => Board(
            sourceId: r['source_id'] as String,
            boardId: r['board_id'] as String,
            title: r['title'] as String,
            description: r['description'] as String,
            isNsfw: (r['is_nsfw'] as int) == 1,
            pages: r['pages'] as int,
            threadsPerPage: r['threads_per_page'] as int,
            supportsCatalog: (r['supports_catalog'] as int) == 1,
            supportsArchive: (r['supports_archive'] as int) == 1,
          ),
        )
        .toList();
  }

  // --- Posts & FTS5 Search ---

  void indexPosts(List<Post> posts) {
    final postStmt = _db.prepare('''
      INSERT INTO posts (
        scoped_id, source_id, board_id, thread_id, post_id, timestamp,
        author, tripcode, subject, comment_raw, comment_text, reply_to_ids,
        is_op, country_code, poster_id
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(scoped_id) DO UPDATE SET
        author = excluded.author,
        subject = excluded.subject,
        comment_raw = excluded.comment_raw,
        comment_text = excluded.comment_text;
    ''');
    final deleteFtsStmt = _db.prepare(
      'DELETE FROM search_index WHERE scoped_id = ?;',
    );
    final insertFtsStmt = _db.prepare('''
      INSERT INTO search_index (
        scoped_id, source_id, board_id, thread_id, post_id, subject, author, comment_text
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
    ''');

    try {
      for (final p in posts) {
        postStmt.execute([
          p.scopedId,
          p.sourceId,
          p.boardId,
          p.threadId,
          p.postId,
          p.timestamp.millisecondsSinceEpoch,
          p.author,
          p.tripcode,
          p.subject,
          p.commentRaw,
          p.commentText,
          p.replyToIds.join(','),
          p.isOp ? 1 : 0,
          p.countryCode,
          p.posterId,
        ]);
        deleteFtsStmt.execute([p.scopedId]);
        insertFtsStmt.execute([
          p.scopedId,
          p.sourceId,
          p.boardId,
          p.threadId,
          p.postId,
          p.subject ?? '',
          p.author,
          p.commentText,
        ]);
      }
    } finally {
      postStmt.dispose();
      deleteFtsStmt.dispose();
      insertFtsStmt.dispose();
    }
  }

  List<SearchHit> searchPosts(String query, {int limit = 50}) {
    final sanitized = query
        .trim()
        .replaceAll('"', '')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '"$w"*')
        .join(' ');
    if (sanitized.isEmpty) return const <SearchHit>[];

    final safeLimit = limit.clamp(1, 500);
    final rows = _db.select(
      '''
      SELECT scoped_id, source_id, board_id, thread_id, post_id, subject, author,
             snippet(search_index, 7, '[', ']', '...', 18) AS snippet
      FROM search_index
      WHERE search_index MATCH ?
      LIMIT ?;
      ''',
      [sanitized, safeLimit],
    );

    return rows
        .map(
          (r) => SearchHit(
            scopedId: r['scoped_id'] as String,
            sourceId: r['source_id'] as String,
            boardId: r['board_id'] as String,
            threadId: r['thread_id'] as String,
            postId: r['post_id'] as String,
            subject: (r['subject'] as String?) ?? '',
            author: (r['author'] as String?) ?? '',
            snippet: (r['snippet'] as String?) ?? '',
          ),
        )
        .toList();
  }

  // --- Downloads ---

  void upsertDownload(Download download) {
    _db.execute(
      '''
      INSERT INTO downloads (
        id, attachment_id, source_id, board_id, thread_id, post_id,
        url, destination_path, filename, status, created_at, updated_at,
        bytes_received, total_bytes, supports_range, etag, sha256_hash,
        retry_count, error_message
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        status = excluded.status,
        updated_at = excluded.updated_at,
        bytes_received = excluded.bytes_received,
        total_bytes = excluded.total_bytes,
        supports_range = excluded.supports_range,
        etag = excluded.etag,
        sha256_hash = excluded.sha256_hash,
        retry_count = excluded.retry_count,
        error_message = excluded.error_message;
      ''',
      [
        download.id,
        download.attachmentId,
        download.sourceId,
        download.boardId,
        download.threadId,
        download.postId,
        download.url,
        download.destinationPath,
        download.filename,
        download.status.name,
        download.createdAt.millisecondsSinceEpoch,
        download.updatedAt.millisecondsSinceEpoch,
        download.bytesReceived,
        download.totalBytes,
        download.supportsRange ? 1 : 0,
        download.etag,
        download.sha256Hash,
        download.retryCount,
        download.errorMessage,
      ],
    );
  }

  List<Download> getDownloads() {
    final rows = _db.select(
      'SELECT * FROM downloads ORDER BY created_at DESC;',
    );
    return rows.map(_rowToDownload).toList();
  }

  void deleteDownload(String id) {
    _db.execute('DELETE FROM downloads WHERE id = ?;', [id]);
  }

  // --- Media Files (deduplication by sha256) ---

  void upsertMediaFile(MediaFile file) {
    _db.execute(
      '''
      INSERT INTO media_files (
        id, attachment_id, source_id, local_path, mime_type,
        file_size_bytes, sha256_hash, created_at, width, height, exported_to_gallery
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        local_path = excluded.local_path,
        exported_to_gallery = excluded.exported_to_gallery;
      ''',
      [
        file.id,
        file.attachmentId,
        file.sourceId,
        file.localPath,
        file.mimeType,
        file.fileSizeBytes,
        file.sha256Hash,
        file.createdAt.millisecondsSinceEpoch,
        file.width,
        file.height,
        file.exportedToGallery ? 1 : 0,
      ],
    );
  }

  MediaFile? findMediaFileBySha256(String sha256Hash) {
    final rows = _db.select(
      'SELECT * FROM media_files WHERE sha256_hash = ? LIMIT 1;',
      [sha256Hash],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return MediaFile(
      id: r['id'] as String,
      attachmentId: r['attachment_id'] as String,
      sourceId: r['source_id'] as String,
      localPath: r['local_path'] as String,
      mimeType: r['mime_type'] as String,
      fileSizeBytes: r['file_size_bytes'] as int,
      sha256Hash: r['sha256_hash'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
      width: r['width'] as int?,
      height: r['height'] as int?,
      exportedToGallery: (r['exported_to_gallery'] as int) == 1,
    );
  }

  List<MediaFile> getMediaFiles() {
    final rows = _db.select(
      'SELECT * FROM media_files ORDER BY created_at DESC;',
    );
    return rows
        .map(
          (r) => MediaFile(
            id: r['id'] as String,
            attachmentId: r['attachment_id'] as String,
            sourceId: r['source_id'] as String,
            localPath: r['local_path'] as String,
            mimeType: r['mime_type'] as String,
            fileSizeBytes: r['file_size_bytes'] as int,
            sha256Hash: r['sha256_hash'] as String,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              r['created_at'] as int,
            ),
            width: r['width'] as int?,
            height: r['height'] as int?,
            exportedToGallery: (r['exported_to_gallery'] as int) == 1,
          ),
        )
        .toList();
  }

  void deleteMediaFile(String id) {
    _db.execute('DELETE FROM media_files WHERE id = ?;', [id]);
  }

  void markMediaFileExportedByPath(String localPath) {
    _db.execute(
      'UPDATE media_files SET exported_to_gallery = 1 WHERE local_path = ?;',
      [localPath],
    );
  }

  // --- Archive Snapshots (immutable, never silently overwritten) ---

  void insertArchiveSnapshot(ArchiveSnapshot snapshot) {
    final encodedPosts = jsonEncode(
      snapshot.posts
          .map(
            (p) => {
              'sourceId': p.sourceId,
              'boardId': p.boardId,
              'threadId': p.threadId,
              'postId': p.postId,
              'timestamp': p.timestamp.millisecondsSinceEpoch,
              'author': p.author,
              'tripcode': p.tripcode,
              'subject': p.subject,
              'commentRaw': p.commentRaw,
              'commentText': p.commentText,
              'isOp': p.isOp,
              'attachments': p.attachments
                  .map(
                    (a) => {
                      'attachmentId': a.attachmentId,
                      'filename': a.filename,
                      'extension': a.extension,
                      'mimeType': a.mimeType,
                      'mediaUrl': a.mediaUrl,
                      'thumbnailUrl': a.thumbnailUrl,
                      'fileSizeBytes': a.fileSizeBytes,
                      'width': a.width,
                      'height': a.height,
                      'mediaKind': a.mediaKind.name,
                    },
                  )
                  .toList(),
            },
          )
          .toList(),
    );

    _db.execute(
      '''
      INSERT INTO archive_snapshots (
        snapshot_id, source_id, board_id, thread_id, captured_at, mode,
        post_count, attachment_count, archive_source_id, storage_path,
        sha256_manifest, title, posts_json
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        snapshot.snapshotId,
        snapshot.sourceId,
        snapshot.boardId,
        snapshot.threadId,
        snapshot.capturedAt.millisecondsSinceEpoch,
        snapshot.mode.name,
        snapshot.postCount,
        snapshot.attachmentCount,
        snapshot.archiveSourceId,
        snapshot.storagePath,
        snapshot.sha256Manifest,
        snapshot.title,
        encodedPosts,
      ],
    );
  }

  List<ArchiveSnapshot> getArchiveSnapshots() {
    final rows = _db.select(
      'SELECT * FROM archive_snapshots ORDER BY captured_at DESC;',
    );
    return rows.map(_rowToSnapshot).toList();
  }

  // --- Favorites & History ---

  void upsertFavorite(Favorite favorite) {
    _db.execute(
      '''
      INSERT INTO favorites (
        id, kind, source_id, board_id, thread_id, post_id, title, subtitle,
        thumbnail_url, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        title = excluded.title,
        subtitle = excluded.subtitle,
        thumbnail_url = excluded.thumbnail_url;
      ''',
      [
        favorite.id,
        favorite.kind.name,
        favorite.sourceId,
        favorite.boardId,
        favorite.threadId,
        favorite.postId,
        favorite.title,
        favorite.subtitle,
        favorite.thumbnailUrl,
        favorite.createdAt.millisecondsSinceEpoch,
      ],
    );
  }

  void removeFavorite(String id) {
    _db.execute('DELETE FROM favorites WHERE id = ?;', [id]);
  }

  List<Favorite> getFavorites() {
    final rows = _db.select(
      'SELECT * FROM favorites ORDER BY created_at DESC;',
    );
    return rows
        .map(
          (r) => Favorite(
            id: r['id'] as String,
            kind: FavoriteKind.values.byName(r['kind'] as String),
            sourceId: r['source_id'] as String,
            boardId: r['board_id'] as String,
            threadId: r['thread_id'] as String?,
            postId: r['post_id'] as String?,
            title: r['title'] as String,
            subtitle: (r['subtitle'] as String?) ?? '',
            thumbnailUrl: r['thumbnail_url'] as String?,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              r['created_at'] as int,
            ),
          ),
        )
        .toList();
  }

  void recordHistory(BrowsingHistory entry) {
    _db.execute(
      '''
      INSERT INTO browsing_history (
        id, source_id, board_id, thread_id, title, visited_at, last_read_post_id
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        title = excluded.title,
        visited_at = excluded.visited_at,
        last_read_post_id = excluded.last_read_post_id;
      ''',
      [
        entry.id,
        entry.sourceId,
        entry.boardId,
        entry.threadId,
        entry.title,
        entry.visitedAt.millisecondsSinceEpoch,
        entry.lastReadPostId,
      ],
    );
  }

  List<BrowsingHistory> getHistory({int limit = 100}) {
    final safeLimit = limit.clamp(1, 500);
    final rows = _db.select(
      'SELECT * FROM browsing_history ORDER BY visited_at DESC LIMIT ?;',
      [safeLimit],
    );
    return rows
        .map(
          (r) => BrowsingHistory(
            id: r['id'] as String,
            sourceId: r['source_id'] as String,
            boardId: r['board_id'] as String,
            threadId: r['thread_id'] as String,
            title: r['title'] as String,
            visitedAt: DateTime.fromMillisecondsSinceEpoch(
              r['visited_at'] as int,
            ),
            lastReadPostId: r['last_read_post_id'] as String?,
          ),
        )
        .toList();
  }

  /// Clears browsing history, FTS5 search index, and cached posts, then
  /// vacuums the SQLite file to reclaim freed pages.
  void clearHistoryAndSearch() {
    _db.execute('DELETE FROM browsing_history;');
    _db.execute('DELETE FROM search_index;');
    _db.execute('DELETE FROM posts;');
    _db.execute('VACUUM;');
  }

  // --- Verification Results ---

  void upsertVerificationResult(VerificationResult result) {
    _db.execute(
      '''
      INSERT INTO verification_results (
        attachment_id, url, state, checked_at, http_status,
        redirect_destination, content_type, file_signature, content_length,
        is_safe, error_message
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(attachment_id) DO UPDATE SET
        url = excluded.url,
        state = excluded.state,
        checked_at = excluded.checked_at,
        http_status = excluded.http_status,
        redirect_destination = excluded.redirect_destination,
        content_type = excluded.content_type,
        file_signature = excluded.file_signature,
        content_length = excluded.content_length,
        is_safe = excluded.is_safe,
        error_message = excluded.error_message;
      ''',
      [
        result.attachmentId,
        result.url,
        result.state.name,
        result.checkedAt.millisecondsSinceEpoch,
        result.httpStatus,
        result.redirectDestination,
        result.contentType,
        result.fileSignature,
        result.contentLength,
        result.isSafe ? 1 : 0,
        result.errorMessage,
      ],
    );
  }

  VerificationResult? getVerificationResult(String attachmentId) {
    final rows = _db.select(
      'SELECT * FROM verification_results WHERE attachment_id = ? LIMIT 1;',
      [attachmentId],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return VerificationResult(
      attachmentId: r['attachment_id'] as String,
      url: r['url'] as String,
      state: VerificationState.values.byName(r['state'] as String),
      checkedAt: DateTime.fromMillisecondsSinceEpoch(r['checked_at'] as int),
      httpStatus: r['http_status'] as int?,
      redirectDestination: r['redirect_destination'] as String?,
      contentType: r['content_type'] as String?,
      fileSignature: r['file_signature'] as String?,
      contentLength: r['content_length'] as int?,
      isSafe: (r['is_safe'] as int) == 1,
      errorMessage: r['error_message'] as String?,
    );
  }

  ImageboardSource _rowToSource(Row r) {
    final capsRaw = (r['capabilities'] as String?) ?? '';
    final caps = capsRaw
        .split(',')
        .where((s) => s.isNotEmpty)
        .map((s) => PluginCapability.values.byName(s))
        .toSet();
    final lastVerified = r['last_verified_at'] as int?;
    return ImageboardSource(
      id: r['id'] as String,
      name: r['name'] as String,
      baseUrl: r['base_url'] as String,
      softwareType: SourceSoftwareType.values.byName(
        r['software_type'] as String,
      ),
      pluginId: r['plugin_id'] as String,
      capabilities: caps,
      healthState: SourceHealthState.values.byName(r['health_state'] as String),
      lastVerifiedAt: lastVerified != null
          ? DateTime.fromMillisecondsSinceEpoch(lastVerified)
          : null,
      supportsArchives: (r['supports_archives'] as int) == 1,
      requiresAuth: (r['requires_auth'] as int) == 1,
      isEnabled: (r['is_enabled'] as int) == 1,
    );
  }

  Download _rowToDownload(Row r) {
    return Download(
      id: r['id'] as String,
      attachmentId: r['attachment_id'] as String,
      sourceId: r['source_id'] as String,
      boardId: r['board_id'] as String,
      threadId: r['thread_id'] as String,
      postId: r['post_id'] as String,
      url: r['url'] as String,
      destinationPath: r['destination_path'] as String,
      filename: r['filename'] as String,
      status: DownloadStatus.values.byName(r['status'] as String),
      createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
      bytesReceived: r['bytes_received'] as int,
      totalBytes: r['total_bytes'] as int?,
      supportsRange: (r['supports_range'] as int) == 1,
      etag: r['etag'] as String?,
      sha256Hash: r['sha256_hash'] as String?,
      retryCount: r['retry_count'] as int,
      errorMessage: r['error_message'] as String?,
    );
  }

  ArchiveSnapshot _rowToSnapshot(Row r) {
    final decoded = jsonDecode((r['posts_json'] as String?) ?? '[]') as List;
    final posts = decoded.map((item) {
      final map = item as Map<String, dynamic>;
      final sourceId = map['sourceId'] as String;
      final boardId = map['boardId'] as String;
      final threadId = map['threadId'] as String;
      final postId = map['postId'] as String;
      final atts = (map['attachments'] as List? ?? []).map((a) {
        final am = a as Map<String, dynamic>;
        return Attachment(
          attachmentId: am['attachmentId'] as String,
          sourceId: sourceId,
          boardId: boardId,
          threadId: threadId,
          postId: postId,
          filename: am['filename'] as String,
          extension: am['extension'] as String,
          mimeType: am['mimeType'] as String,
          mediaUrl: am['mediaUrl'] as String,
          thumbnailUrl: am['thumbnailUrl'] as String?,
          fileSizeBytes: (am['fileSizeBytes'] as num?)?.toInt() ?? 0,
          width: (am['width'] as num?)?.toInt(),
          height: (am['height'] as num?)?.toInt(),
          mediaKind: MediaKind.values.byName(
            (am['mediaKind'] as String?) ?? 'unknown',
          ),
        );
      }).toList();

      return Post(
        sourceId: sourceId,
        boardId: boardId,
        threadId: threadId,
        postId: postId,
        timestamp: DateTime.fromMillisecondsSinceEpoch(
          (map['timestamp'] as num).toInt(),
        ),
        author: (map['author'] as String?) ?? 'Anonymous',
        tripcode: map['tripcode'] as String?,
        subject: map['subject'] as String?,
        commentRaw: (map['commentRaw'] as String?) ?? '',
        commentText: (map['commentText'] as String?) ?? '',
        isOp: (map['isOp'] as bool?) ?? false,
        attachments: atts,
      );
    }).toList();

    return ArchiveSnapshot(
      snapshotId: r['snapshot_id'] as String,
      sourceId: r['source_id'] as String,
      boardId: r['board_id'] as String,
      threadId: r['thread_id'] as String,
      capturedAt: DateTime.fromMillisecondsSinceEpoch(r['captured_at'] as int),
      mode: ArchivePreservationMode.values.byName(r['mode'] as String),
      postCount: r['post_count'] as int,
      attachmentCount: r['attachment_count'] as int,
      archiveSourceId: r['archive_source_id'] as String?,
      storagePath: r['storage_path'] as String?,
      sha256Manifest: r['sha256_manifest'] as String?,
      title: (r['title'] as String?) ?? '',
      posts: posts,
    );
  }
}
