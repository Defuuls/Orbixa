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
    this.postedAt,
  });

  final String scopedId;
  final String sourceId;
  final String boardId;
  final String threadId;
  final String postId;
  final String subject;
  final String author;

  /// The part of the post around the words found. Each of them stands between
  /// [matchStart] and [matchEnd], which no post contains.
  final String snippet;

  static const matchStart = '\u{E000}';
  static const matchEnd = '\u{E001}';
  final DateTime? postedAt;
}

/// How search results are sorted: best match first, or newest first.
enum SearchOrder { top, latest }

/// Persistent SQLite + FTS5 database for Orbixa.
class OrbixaDatabase {
  OrbixaDatabase._(this._db);

  final Database _db;

  factory OrbixaDatabase.openFile(String path) {
    final db = sqlite3.open(path);
    db.execute('PRAGMA journal_mode = WAL;');
    db.execute('PRAGMA synchronous = NORMAL;');
    OrbixaSchema.migrate(db);
    return OrbixaDatabase._(db);
  }

  factory OrbixaDatabase.openInMemory() {
    final db = sqlite3.openInMemory();
    OrbixaSchema.migrate(db);
    return OrbixaDatabase._(db);
  }

  /// Uses a connection that is already open. Tests pass one that counts reads.
  factory OrbixaDatabase.withConnection(Database db) {
    OrbixaSchema.migrate(db);
    return OrbixaDatabase._(db);
  }

  /// Current SQLite journal mode (e.g. `wal` for file-backed DBs, `memory` in-memory).
  String get journalMode {
    final rows = _db.select('PRAGMA journal_mode;');
    if (rows.isEmpty) return '';
    return (rows.first.values.first?.toString() ?? '').toLowerCase();
  }

  T _inTransaction<T>(T Function() action) {
    _db.execute('BEGIN IMMEDIATE;');
    try {
      final result = action();
      _db.execute('COMMIT;');
      return result;
    } catch (_) {
      _db.execute('ROLLBACK;');
      rethrow;
    }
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
    if (boards.isEmpty) return;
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
      _inTransaction(() {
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
      });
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

  /// Upserts [posts] and updates FTS5 `search_index` inside a single SQLite
  /// transaction, skipping rows whose indexed fields have not changed.
  ///
  /// Returns the number of posts actually written/re-indexed.
  int indexPosts(List<Post> posts) {
    if (posts.isEmpty) return 0;
    return _inTransaction(() => _indexPostsInCurrentTx(posts));
  }

  int _indexPostsInCurrentTx(List<Post> posts) {
    final existingStmt = _db.prepare(
      'SELECT author, subject, comment_raw, comment_text FROM posts WHERE scoped_id = ?;',
    );
    final postStmt = _db.prepare('''
      INSERT INTO posts (
        scoped_id, source_id, board_id, thread_id, post_id, timestamp,
        author, tripcode, subject, comment_raw, comment_text, reply_to_ids,
        is_op, country_code, poster_id
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(scoped_id) DO UPDATE SET
        author = excluded.author,
        tripcode = excluded.tripcode,
        subject = excluded.subject,
        comment_raw = excluded.comment_raw,
        comment_text = excluded.comment_text,
        reply_to_ids = excluded.reply_to_ids,
        country_code = excluded.country_code,
        poster_id = excluded.poster_id;
    ''');
    final deleteFtsStmt = _db.prepare(
      'DELETE FROM search_index WHERE scoped_id = ?;',
    );
    final insertFtsStmt = _db.prepare('''
      INSERT INTO search_index (
        scoped_id, source_id, board_id, thread_id, post_id, subject, author, comment_text, filenames
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
    ''');

    try {
      var written = 0;
      for (final p in posts) {
        final existing = existingStmt.select([p.scopedId]);
        if (existing.isNotEmpty) {
          final row = existing.first;
          final unchanged =
              row['author'] == p.author &&
              row['subject'] == p.subject &&
              row['comment_raw'] == p.commentRaw &&
              row['comment_text'] == p.commentText;
          if (unchanged) {
            continue;
          }
        }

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
        if (existing.isNotEmpty) {
          deleteFtsStmt.execute([p.scopedId]);
        }
        insertFtsStmt.execute([
          p.scopedId,
          p.sourceId,
          p.boardId,
          p.threadId,
          p.postId,
          p.subject ?? '',
          p.author,
          p.commentText,
          p.attachments.map((a) => a.fullFilename).join(' '),
        ]);
        written++;
      }
      return written;
    } finally {
      existingStmt.dispose();
      postStmt.dispose();
      deleteFtsStmt.dispose();
      insertFtsStmt.dispose();
    }
  }

  void _upsertThreadsInCurrentTx(List<Thread> threads) {
    final stmt = _db.prepare('''
      INSERT INTO threads (
        scoped_id, source_id, board_id, thread_id, subject,
        reply_count, image_count, is_sticky, is_locked, is_archived, last_modified
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(scoped_id) DO UPDATE SET
        subject = excluded.subject,
        reply_count = excluded.reply_count,
        image_count = excluded.image_count,
        is_sticky = excluded.is_sticky,
        is_locked = excluded.is_locked,
        is_archived = excluded.is_archived,
        last_modified = excluded.last_modified;
    ''');
    try {
      for (final t in threads) {
        stmt.execute([
          t.scopedId,
          t.sourceId,
          t.boardId,
          t.threadId,
          t.subject,
          t.replyCount,
          t.imageCount,
          t.isSticky ? 1 : 0,
          t.isLocked ? 1 : 0,
          t.isArchived ? 1 : 0,
          t.lastModified?.millisecondsSinceEpoch,
        ]);
      }
    } finally {
      stmt.dispose();
    }
  }

  void _upsertAttachmentsInCurrentTx(Iterable<Attachment> attachments) {
    final stmt = _db.prepare('''
      INSERT INTO attachments (
        scoped_id, attachment_id, source_id, board_id, thread_id, post_id,
        filename, extension, mime_type, media_url, thumbnail_url,
        file_size_bytes, width, height, duration_seconds,
        md5_hash, sha256_hash, media_kind, is_spoiler
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(scoped_id) DO UPDATE SET
        filename = excluded.filename,
        extension = excluded.extension,
        mime_type = excluded.mime_type,
        media_url = excluded.media_url,
        thumbnail_url = excluded.thumbnail_url,
        file_size_bytes = excluded.file_size_bytes,
        width = excluded.width,
        height = excluded.height,
        duration_seconds = excluded.duration_seconds,
        md5_hash = excluded.md5_hash,
        sha256_hash = excluded.sha256_hash,
        media_kind = excluded.media_kind,
        is_spoiler = excluded.is_spoiler;
    ''');
    try {
      for (final a in attachments) {
        stmt.execute([
          a.scopedId,
          a.attachmentId,
          a.sourceId,
          a.boardId,
          a.threadId,
          a.postId,
          a.filename,
          a.extension,
          a.mimeType,
          a.mediaUrl,
          a.thumbnailUrl,
          a.fileSizeBytes,
          a.width,
          a.height,
          a.durationSeconds,
          a.md5Hash,
          a.sha256Hash,
          a.mediaKind.name,
          a.isSpoiler ? 1 : 0,
        ]);
      }
    } finally {
      stmt.dispose();
    }
  }

  /// Persists catalog thread summaries, OP posts (with FTS5), and OP
  /// attachments in a single transaction so catalogs can render offline.
  void cacheCatalog(List<Thread> threads) {
    if (threads.isEmpty) return;
    _inTransaction(() {
      _upsertThreadsInCurrentTx(threads);
      final opPosts = threads.map((t) => t.opPost).toList();
      _indexPostsInCurrentTx(opPosts);
      _upsertAttachmentsInCurrentTx(opPosts.expand((p) => p.attachments));
    });
  }

  /// Persists a full hydrated thread, all posts (with FTS5), and all
  /// attachments in a single transaction for offline fallback.
  void cacheThread(Thread thread) {
    final allPosts = thread.posts.isNotEmpty ? thread.posts : [thread.opPost];
    _inTransaction(() {
      _upsertThreadsInCurrentTx([thread]);
      _indexPostsInCurrentTx(allPosts);
      _upsertAttachmentsInCurrentTx(allPosts.expand((p) => p.attachments));
    });
  }

  /// Reconstructs cached catalog threads for [sourceId]/[boardId], including
  /// OP posts, OP attachments, and thread metadata.
  List<Thread> getCachedCatalog(String sourceId, String boardId) {
    final threadRows = _db.select(
      '''
      SELECT * FROM threads
      WHERE source_id = ? AND board_id = ?
      ORDER BY is_sticky DESC, COALESCE(last_modified, 0) DESC, thread_id DESC;
      ''',
      [sourceId, boardId],
    );
    if (threadRows.isEmpty) return const <Thread>[];

    final opRows = _db.select(
      '''
      SELECT * FROM posts
      WHERE source_id = ? AND board_id = ? AND is_op = 1;
      ''',
      [sourceId, boardId],
    );
    final attRows = _db.select(
      '''
      SELECT a.* FROM posts p
      JOIN attachments a
        ON a.source_id = p.source_id AND a.board_id = p.board_id
       AND a.thread_id = p.thread_id AND a.post_id = p.post_id
      WHERE p.source_id = ? AND p.board_id = ? AND p.is_op = 1;
      ''',
      [sourceId, boardId],
    );

    final attByPostKey = <String, List<Attachment>>{};
    for (final r in attRows) {
      final att = _rowToAttachment(r);
      final key = '${att.threadId}:${att.postId}';
      attByPostKey.putIfAbsent(key, () => <Attachment>[]).add(att);
    }

    final opByThreadId = <String, Post>{};
    for (final r in opRows) {
      final threadId = r['thread_id'] as String;
      final postId = r['post_id'] as String;
      opByThreadId[threadId] = _rowToPost(
        r,
        attachments: attByPostKey['$threadId:$postId'] ?? const <Attachment>[],
      );
    }

    final threads = <Thread>[];
    for (final r in threadRows) {
      final threadId = r['thread_id'] as String;
      final op = opByThreadId[threadId];
      if (op == null) continue;
      final lastModMs = r['last_modified'] as int?;
      threads.add(
        Thread(
          sourceId: sourceId,
          boardId: boardId,
          threadId: threadId,
          opPost: op,
          subject: r['subject'] as String?,
          replyCount: r['reply_count'] as int? ?? 0,
          imageCount: r['image_count'] as int? ?? 0,
          isSticky: (r['is_sticky'] as int? ?? 0) == 1,
          isLocked: (r['is_locked'] as int? ?? 0) == 1,
          isArchived: (r['is_archived'] as int? ?? 0) == 1,
          lastModified: lastModMs != null
              ? DateTime.fromMillisecondsSinceEpoch(lastModMs)
              : null,
        ),
      );
    }
    return threads;
  }

  /// Reconstructs a cached thread and all stored posts/attachments from SQLite,
  /// or returns `null` if no posts have been cached for that thread.
  Thread? getCachedThread(String sourceId, String boardId, String threadId) {
    final postRows = _db.select(
      '''
      SELECT * FROM posts
      WHERE source_id = ? AND board_id = ? AND thread_id = ?
      ORDER BY is_op DESC, timestamp ASC, post_id ASC;
      ''',
      [sourceId, boardId, threadId],
    );
    if (postRows.isEmpty) return null;

    final attRows = _db.select(
      '''
      SELECT * FROM attachments
      WHERE source_id = ? AND board_id = ? AND thread_id = ?;
      ''',
      [sourceId, boardId, threadId],
    );
    final attByPostId = <String, List<Attachment>>{};
    for (final r in attRows) {
      final att = _rowToAttachment(r);
      attByPostId.putIfAbsent(att.postId, () => <Attachment>[]).add(att);
    }

    final posts = postRows
        .map(
          (r) => _rowToPost(
            r,
            attachments:
                attByPostId[r['post_id'] as String] ?? const <Attachment>[],
          ),
        )
        .toList();
    final opPost = posts.firstWhere((p) => p.isOp, orElse: () => posts.first);

    final threadRows = _db.select(
      'SELECT * FROM threads WHERE scoped_id = ?;',
      ['$sourceId:$boardId:$threadId'],
    );
    final meta = threadRows.isNotEmpty ? threadRows.first : null;
    final lastModMs = meta?['last_modified'] as int?;
    final totalImages = posts.fold<int>(
      0,
      (sum, p) => sum + p.attachments.length,
    );

    return Thread(
      sourceId: sourceId,
      boardId: boardId,
      threadId: threadId,
      opPost: opPost,
      subject: (meta?['subject'] as String?) ?? opPost.subject,
      replyCount:
          (meta?['reply_count'] as int?) ??
          (posts.length > 1 ? posts.length - 1 : 0),
      imageCount: (meta?['image_count'] as int?) ?? totalImages,
      isSticky: (meta?['is_sticky'] as int? ?? 0) == 1,
      isLocked: (meta?['is_locked'] as int? ?? 0) == 1,
      isArchived: (meta?['is_archived'] as int? ?? 0) == 1,
      lastModified: lastModMs != null
          ? DateTime.fromMillisecondsSinceEpoch(lastModMs)
          : posts.last.timestamp,
      posts: posts,
    );
  }

  Post _rowToPost(
    Row r, {
    List<Attachment> attachments = const <Attachment>[],
  }) {
    final replyRaw = (r['reply_to_ids'] as String?) ?? '';
    return Post(
      sourceId: r['source_id'] as String,
      boardId: r['board_id'] as String,
      threadId: r['thread_id'] as String,
      postId: r['post_id'] as String,
      timestamp: DateTime.fromMillisecondsSinceEpoch(r['timestamp'] as int),
      author: (r['author'] as String?) ?? 'Anonymous',
      tripcode: r['tripcode'] as String?,
      subject: r['subject'] as String?,
      commentRaw: (r['comment_raw'] as String?) ?? '',
      commentText: (r['comment_text'] as String?) ?? '',
      attachments: attachments,
      replyToIds: replyRaw.isEmpty
          ? const <String>[]
          : replyRaw.split(',').where((e) => e.isNotEmpty).toList(),
      isOp: (r['is_op'] as int? ?? 0) == 1,
      countryCode: r['country_code'] as String?,
      posterId: r['poster_id'] as String?,
    );
  }

  Attachment _rowToAttachment(Row r) {
    final kindRaw = (r['media_kind'] as String?) ?? 'unknown';
    final mediaKind = MediaKind.values.firstWhere(
      (k) => k.name == kindRaw,
      orElse: () => MediaKind.unknown,
    );
    return Attachment(
      attachmentId: r['attachment_id'] as String,
      sourceId: r['source_id'] as String,
      boardId: r['board_id'] as String,
      threadId: r['thread_id'] as String,
      postId: r['post_id'] as String,
      filename: r['filename'] as String,
      extension: r['extension'] as String,
      mimeType: r['mime_type'] as String,
      mediaUrl: r['media_url'] as String,
      thumbnailUrl: r['thumbnail_url'] as String?,
      fileSizeBytes: r['file_size_bytes'] as int? ?? 0,
      width: r['width'] as int?,
      height: r['height'] as int?,
      durationSeconds: (r['duration_seconds'] as num?)?.toDouble(),
      md5Hash: r['md5_hash'] as String?,
      sha256Hash: r['sha256_hash'] as String?,
      mediaKind: mediaKind,
      isSpoiler: (r['is_spoiler'] as int? ?? 0) == 1,
    );
  }

  /// Saved posts that hold every word of [query], or a word that starts with
  /// it, in the title, name, text or file names.
  List<SearchHit> searchPosts(
    String query, {
    int limit = 50,
    SearchOrder order = SearchOrder.top,
  }) {
    final sanitized = query
        .trim()
        .replaceAll('"', '')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '"$w"*')
        .join(' ');
    if (sanitized.isEmpty) return const <SearchHit>[];

    final safeLimit = limit.clamp(1, 500);
    // A match in the title counts most. The first five columns are ids and
    // can't match.
    final (score, sorting) = switch (order) {
      SearchOrder.top => (
        'bm25(search_index, 0, 0, 0, 0, 0, 5.0, 1.0, 1.0, 1.0)',
        'score, posted_at DESC',
      ),
      SearchOrder.latest => ('0', 'posted_at DESC'),
    };
    // Sorts first and cuts the snippets after, because a common word matches
    // thousands of posts and only a few are shown.
    final rows = _db.select(
      '''
      WITH hits AS MATERIALIZED (
        SELECT search_index.rowid AS hit, p.timestamp AS posted_at,
               $score AS score
        FROM search_index
        LEFT JOIN posts p ON p.scoped_id = search_index.scoped_id
        WHERE search_index MATCH ?1
        ORDER BY $sorting
        LIMIT ?2
      )
      SELECT search_index.*, hits.posted_at,
             COALESCE(NULLIF(search_index.subject, ''), NULLIF(t.subject, ''), '') AS resolved_subject,
             snippet(search_index, 7, '${SearchHit.matchStart}',
               '${SearchHit.matchEnd}', '...', 18) AS snippet
      FROM hits
      JOIN search_index ON search_index.rowid = hits.hit
      LEFT JOIN threads t
        ON t.scoped_id = (search_index.source_id || ':' || search_index.board_id || ':' || search_index.thread_id)
      WHERE search_index MATCH ?1
      ORDER BY $sorting;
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
            subject: (r['resolved_subject'] as String?) ?? '',
            author: (r['author'] as String?) ?? '',
            snippet: (r['snippet'] as String?) ?? '',
            postedAt: r['posted_at'] == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(r['posted_at'] as int),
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

  void updateDownloadDestination(String id, String destinationPath) {
    _db.execute('UPDATE downloads SET destination_path = ? WHERE id = ?;', [
      destinationPath,
      id,
    ]);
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

  void updateMediaFilePath(String id, String localPath) {
    _db.execute('UPDATE media_files SET local_path = ? WHERE id = ?;', [
      localPath,
      id,
    ]);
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

    if (snapshot.posts.isNotEmpty) {
      _inTransaction(() {
        final delFts = _db.prepare(
          'DELETE FROM search_index WHERE scoped_id = ?;',
        );
        final insFts = _db.prepare('''
          INSERT INTO search_index (
            scoped_id, source_id, board_id, thread_id, post_id,
            subject, author, comment_text, filenames
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
        ''');
        try {
          for (final p in snapshot.posts) {
            delFts.execute([p.scopedId]);
            final effectiveSubject =
                (p.subject != null && p.subject!.trim().isNotEmpty)
                ? p.subject!
                : (p.isOp ? snapshot.title : '');
            insFts.execute([
              p.scopedId,
              p.sourceId,
              p.boardId,
              p.threadId,
              p.postId,
              effectiveSubject,
              p.author,
              p.commentText,
              p.attachments.map((a) => a.fullFilename).join(' '),
            ]);
          }
        } finally {
          delFts.dispose();
          insFts.dispose();
        }
      });
    }
  }

  List<ArchiveSnapshot> getArchiveSnapshots() {
    final rows = _db.select(
      'SELECT * FROM archive_snapshots ORDER BY captured_at DESC;',
    );
    return rows.map(_rowToSnapshot).toList();
  }

  void deleteArchiveSnapshot(String snapshotId) {
    _db.execute('DELETE FROM archive_snapshots WHERE snapshot_id = ?;', [
      snapshotId,
    ]);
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
        id, source_id, board_id, thread_id, title, visited_at, last_read_post_id, thumbnail_url
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        title = excluded.title,
        visited_at = excluded.visited_at,
        last_read_post_id = excluded.last_read_post_id,
        thumbnail_url = COALESCE(excluded.thumbnail_url, browsing_history.thumbnail_url);
      ''',
      [
        entry.id,
        entry.sourceId,
        entry.boardId,
        entry.threadId,
        entry.title,
        entry.visitedAt.millisecondsSinceEpoch,
        entry.lastReadPostId,
        entry.thumbnailUrl,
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
            thumbnailUrl: r['thumbnail_url'] as String?,
          ),
        )
        .toList();
  }

  /// Total number of cached posts currently stored in SQLite.
  int get indexedPostCount {
    final rows = _db.select('SELECT COUNT(*) AS c FROM posts;');
    return (rows.first['c'] as int?) ?? 0;
  }

  /// Deletes cached posts, search index entries, attachments, threads, and
  /// browsing history older than [retention] unless the thread is favorited.
  ///
  /// Immutable [archive_snapshots], [favorites], [downloads], and [media_files]
  /// are never touched. Returns the number of pruned post rows.
  int pruneOldCachedData({
    Duration retention = const Duration(days: 30),
    DateTime? now,
  }) {
    if (retention <= Duration.zero) return 0;
    final cutoffMs = (now ?? DateTime.now())
        .subtract(retention)
        .millisecondsSinceEpoch;

    final prunedPosts = _inTransaction(() {
      final candidateRows = _db.select(
        '''
        SELECT p.scoped_id
        FROM posts p
        WHERE p.timestamp < ?
          AND NOT EXISTS (
            SELECT 1 FROM favorites f
            WHERE f.kind = 'thread'
              AND f.source_id = p.source_id
              AND f.board_id = p.board_id
              AND f.thread_id = p.thread_id
          );
        ''',
        [cutoffMs],
      );
      if (candidateRows.isNotEmpty) {
        final delFts = _db.prepare(
          'DELETE FROM search_index WHERE scoped_id = ?;',
        );
        final delPost = _db.prepare('DELETE FROM posts WHERE scoped_id = ?;');
        try {
          for (final r in candidateRows) {
            final scopedId = r['scoped_id'] as String;
            delFts.execute([scopedId]);
            delPost.execute([scopedId]);
          }
        } finally {
          delFts.dispose();
          delPost.dispose();
        }
      }

      // Remove attachments belonging to pruned posts.
      _db.execute('''
        DELETE FROM attachments
        WHERE NOT EXISTS (
          SELECT 1 FROM posts p
          WHERE p.source_id = attachments.source_id
            AND p.board_id = attachments.board_id
            AND p.thread_id = attachments.thread_id
            AND p.post_id = attachments.post_id
        );
      ''');

      // Remove expired thread summaries that have no remaining posts and are not favorited.
      _db.execute(
        '''
        DELETE FROM threads
        WHERE COALESCE(last_modified, 0) < ?
          AND NOT EXISTS (
            SELECT 1 FROM posts p
            WHERE p.source_id = threads.source_id
              AND p.board_id = threads.board_id
              AND p.thread_id = threads.thread_id
          )
          AND NOT EXISTS (
            SELECT 1 FROM favorites f
            WHERE f.kind = 'thread'
              AND f.source_id = threads.source_id
              AND f.board_id = threads.board_id
              AND f.thread_id = threads.thread_id
          );
        ''',
        [cutoffMs],
      );

      _db.execute('DELETE FROM browsing_history WHERE visited_at < ?;', [
        cutoffMs,
      ]);
      return candidateRows.length;
    });

    if (prunedPosts > 0 && journalMode == 'wal') {
      _db.execute('PRAGMA wal_checkpoint(TRUNCATE);');
    }
    return prunedPosts;
  }

  /// Removes `media_files` entries older than [olderThan] that do not belong
  /// to any favorited thread, returning their `local_path`s for disk cleanup.
  List<String> pruneUnstarredMediaFiles({
    Duration olderThan = const Duration(days: 30),
    DateTime? now,
  }) {
    if (olderThan <= Duration.zero) return const <String>[];
    final cutoffMs = (now ?? DateTime.now())
        .subtract(olderThan)
        .millisecondsSinceEpoch;

    return _inTransaction(() {
      final rows = _db.select(
        '''
        SELECT mf.id, mf.local_path
        FROM media_files mf
        WHERE mf.created_at < ?
          AND NOT EXISTS (
            SELECT 1
            FROM attachments a
            INNER JOIN favorites f
              ON f.kind = 'thread'
             AND f.source_id = a.source_id
             AND f.board_id = a.board_id
             AND f.thread_id = a.thread_id
            WHERE a.attachment_id = mf.attachment_id
              AND a.source_id = mf.source_id
          );
        ''',
        [cutoffMs],
      );
      if (rows.isEmpty) return const <String>[];

      final paths = <String>[];
      final delStmt = _db.prepare('DELETE FROM media_files WHERE id = ?;');
      try {
        for (final row in rows) {
          delStmt.execute([row['id'] as String]);
          final path = row['local_path'] as String?;
          if (path != null && path.isNotEmpty) {
            paths.add(path);
          }
        }
      } finally {
        delStmt.dispose();
      }
      return paths;
    });
  }

  /// Updates `last_accessed_at` for LRU storage quota tracking.
  void touchMediaFileAccess(String id, {DateTime? now}) {
    final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
    _db.execute('UPDATE media_files SET last_accessed_at = ? WHERE id = ?;', [
      ts,
      id,
    ]);
  }

  /// Estimates item count and total bytes that [pruneUnstarredMediaFiles] would free.
  ({int count, int totalBytes}) estimatePruneUnstarredMedia({
    Duration olderThan = const Duration(days: 30),
    DateTime? now,
  }) {
    if (olderThan <= Duration.zero) return (count: 0, totalBytes: 0);
    final cutoffMs = (now ?? DateTime.now())
        .subtract(olderThan)
        .millisecondsSinceEpoch;
    final row = _db
        .select(
          '''
      SELECT COUNT(*) AS cnt, COALESCE(SUM(mf.file_size_bytes), 0) AS total
      FROM media_files mf
      WHERE mf.created_at < ?
        AND NOT EXISTS (
          SELECT 1
          FROM attachments a
          INNER JOIN favorites f
            ON f.kind = 'thread'
           AND f.source_id = a.source_id
           AND f.board_id = a.board_id
           AND f.thread_id = a.thread_id
          WHERE a.attachment_id = mf.attachment_id
            AND a.source_id = mf.source_id
        );
      ''',
          [cutoffMs],
        )
        .first;
    return (
      count: (row['cnt'] as int?) ?? 0,
      totalBytes: (row['total'] as int?) ?? 0,
    );
  }

  /// Estimates item count and total bytes that [enforceStorageQuotaLru] would free.
  ({int count, int totalBytes}) estimateMediaQuotaPruning({
    required int maxBytes,
  }) {
    if (maxBytes <= 0) return (count: 0, totalBytes: 0);
    final totalRow = _db
        .select(
          'SELECT COALESCE(SUM(file_size_bytes), 0) AS total FROM media_files;',
        )
        .first;
    var currentTotal = (totalRow['total'] as int?) ?? 0;
    if (currentTotal <= maxBytes) return (count: 0, totalBytes: 0);

    final candidates = _db.select('''
      SELECT mf.file_size_bytes
      FROM media_files mf
      WHERE NOT EXISTS (
        SELECT 1
        FROM attachments a
        INNER JOIN favorites f
          ON f.kind = 'thread'
         AND f.source_id = a.source_id
         AND f.board_id = a.board_id
         AND f.thread_id = a.thread_id
        WHERE a.attachment_id = mf.attachment_id
          AND a.source_id = mf.source_id
      )
      ORDER BY COALESCE(mf.last_accessed_at, mf.created_at) ASC, mf.created_at ASC;
    ''');

    var count = 0;
    var freed = 0;
    for (final r in candidates) {
      if (currentTotal <= maxBytes) break;
      final size = (r['file_size_bytes'] as int?) ?? 0;
      currentTotal -= size;
      freed += size;
      count += 1;
    }
    return (count: count, totalBytes: freed);
  }

  /// Enforces a [maxBytes] disk quota by deleting least-recently-accessed
  /// unstarred media records, returning their `local_path`s for disk removal.
  List<String> enforceStorageQuotaLru({required int maxBytes}) {
    if (maxBytes <= 0) return const <String>[];
    return _inTransaction(() {
      final totalRow = _db
          .select(
            'SELECT COALESCE(SUM(file_size_bytes), 0) AS total FROM media_files;',
          )
          .first;
      var currentTotal = (totalRow['total'] as int?) ?? 0;
      if (currentTotal <= maxBytes) return const <String>[];

      final candidates = _db.select('''
        SELECT mf.id, mf.local_path, mf.file_size_bytes
        FROM media_files mf
        WHERE NOT EXISTS (
          SELECT 1
          FROM attachments a
          INNER JOIN favorites f
            ON f.kind = 'thread'
           AND f.source_id = a.source_id
           AND f.board_id = a.board_id
           AND f.thread_id = a.thread_id
          WHERE a.attachment_id = mf.attachment_id
            AND a.source_id = mf.source_id
        )
        ORDER BY COALESCE(mf.last_accessed_at, mf.created_at) ASC, mf.created_at ASC;
      ''');

      final removedPaths = <String>[];
      final delStmt = _db.prepare('DELETE FROM media_files WHERE id = ?;');
      try {
        for (final r in candidates) {
          if (currentTotal <= maxBytes) break;
          final id = r['id'] as String;
          final size = (r['file_size_bytes'] as int?) ?? 0;
          final path = r['local_path'] as String?;
          delStmt.execute([id]);
          currentTotal -= size;
          if (path != null && path.isNotEmpty) {
            removedPaths.add(path);
          }
        }
      } finally {
        delStmt.dispose();
      }
      return removedPaths;
    });
  }

  /// Returns counts of cached threads and posts that [clearHistoryAndSearch] will remove.
  ({int threadCount, int postCount}) estimateClearHistoryAndSearch() {
    final tRow = _db.select('SELECT COUNT(*) AS cnt FROM threads;').first;
    final pRow = _db.select('SELECT COUNT(*) AS cnt FROM posts;').first;
    return (
      threadCount: (tRow['cnt'] as int?) ?? 0,
      postCount: (pRow['cnt'] as int?) ?? 0,
    );
  }

  /// Clears browsing history, FTS5 search index, and cached threads/posts/attachments,
  /// then vacuums the SQLite file to reclaim freed pages.
  void clearHistoryAndSearch() {
    _inTransaction(() {
      _db.execute('DELETE FROM browsing_history;');
      _db.execute('DELETE FROM search_index;');
      _db.execute('DELETE FROM attachments;');
      _db.execute('DELETE FROM posts;');
      _db.execute('DELETE FROM threads;');
    });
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

  // --- Unified Roadmap Phase 2: Perceptual Hash, Masonry Wall & Filter Rules ---

  /// Goes up whenever an image hash is saved, so that code which keeps hashes
  /// in memory knows when to read them again.
  int get perceptualHashVersion => _perceptualHashVersion;
  int _perceptualHashVersion = 0;

  void updateMediaPerceptualHash({
    required String attachmentId,
    required String sourceId,
    required String perceptualHash,
  }) {
    _db.execute(
      'UPDATE media_files SET perceptual_hash = ? WHERE attachment_id = ? AND source_id = ?;',
      [perceptualHash, attachmentId, sourceId],
    );
    _db.execute(
      'UPDATE attachments SET perceptual_hash = ? WHERE attachment_id = ? AND source_id = ?;',
      [perceptualHash, attachmentId, sourceId],
    );
    _perceptualHashVersion++;
  }

  /// Saved hashes of many images at once, by attachment id. Images without a
  /// hash are left out. Picks the same hash as [getMediaPerceptualHash].
  Map<String, String> getMediaPerceptualHashes({
    required String sourceId,
    required Iterable<String> attachmentIds,
  }) {
    const chunkSize = 500;
    final ids = attachmentIds.toSet().toList();
    final hashes = <String, String>{};
    for (var start = 0; start < ids.length; start += chunkSize) {
      final chunk = ids.skip(start).take(chunkSize).toList();
      final marks = List.filled(chunk.length, '?').join(', ');
      // The hash of a downloaded file comes second, so it wins.
      for (final table in const ['attachments', 'media_files']) {
        final rows = _db.select(
          'SELECT attachment_id, perceptual_hash FROM $table '
          'WHERE source_id = ? AND perceptual_hash IS NOT NULL '
          'AND attachment_id IN ($marks);',
          [sourceId, ...chunk],
        );
        for (final row in rows) {
          hashes[row['attachment_id'] as String] =
              row['perceptual_hash'] as String;
        }
      }
    }
    return hashes;
  }

  String? getMediaPerceptualHash({
    required String attachmentId,
    required String sourceId,
  }) {
    final rows = _db.select(
      '''
      SELECT perceptual_hash FROM media_files
      WHERE attachment_id = ? AND source_id = ? AND perceptual_hash IS NOT NULL
      LIMIT 1;
      ''',
      [attachmentId, sourceId],
    );
    if (rows.isNotEmpty) {
      return rows.first['perceptual_hash'] as String?;
    }
    final attRows = _db.select(
      '''
      SELECT perceptual_hash FROM attachments
      WHERE attachment_id = ? AND source_id = ? AND perceptual_hash IS NOT NULL
      LIMIT 1;
      ''',
      [attachmentId, sourceId],
    );
    if (attRows.isNotEmpty) {
      return attRows.first['perceptual_hash'] as String?;
    }
    return null;
  }

  /// Finds other threads containing media with a matching or near-matching
  /// 64-bit hex perceptual hash (Hamming distance <= [maxHammingDistance]).
  ///
  /// To look up several hashes, load the index once instead.
  List<PerceptualMatch> findThreadsWithPerceptualHash(
    String perceptualHash, {
    String? excludeThreadScopedId,
    int maxHammingDistance = 6,
  }) {
    if (perceptualHash.length != 16) return const [];
    return loadPerceptualHashIndex().findThreads(
      perceptualHash,
      excludeThreadScopedId: excludeThreadScopedId,
      maxHammingDistance: maxHammingDistance,
    );
  }

  /// Reads every saved image that has a hash, for any number of searches.
  PerceptualHashIndex loadPerceptualHashIndex() {
    final rows = _db.select('''
      SELECT DISTINCT
        a.source_id,
        a.board_id,
        a.thread_id,
        a.post_id,
        a.attachment_id,
        a.perceptual_hash,
        t.subject
      FROM attachments a
      LEFT JOIN threads t
        ON t.source_id = a.source_id
       AND t.board_id = a.board_id
       AND t.thread_id = a.thread_id
      WHERE a.perceptual_hash IS NOT NULL AND a.perceptual_hash != '';
    ''');
    return PerceptualHashIndex._([
      for (final r in rows)
        if ((r['perceptual_hash'] as String).length == 16)
          (
            hash: r['perceptual_hash'] as String,
            match: PerceptualMatch(
              sourceId: r['source_id'] as String,
              boardId: r['board_id'] as String,
              threadId: r['thread_id'] as String,
              postId: r['post_id'] as String,
              attachmentId: r['attachment_id'] as String,
              threadTitle:
                  (r['subject'] as String?) ??
                  '/${r['board_id']}/ #${r['thread_id']}',
              hammingDistance: 0,
            ),
          ),
    ]);
  }

  static int hammingDistanceHex64(String a, String b) {
    if (a.length != 16 || b.length != 16) return 64;
    var dist = 0;
    for (var i = 0; i < 16; i += 4) {
      final va = int.tryParse(a.substring(i, i + 4), radix: 16) ?? 0;
      final vb = int.tryParse(b.substring(i, i + 4), radix: 16) ?? 0;
      var xor = va ^ vb;
      while (xor != 0) {
        xor &= xor - 1;
        dist++;
      }
    }
    return dist;
  }

  /// Board and thread that currently cache [attachmentId] for [sourceId].
  ({String boardId, String threadId})? findCachedAttachmentScope({
    required String attachmentId,
    required String sourceId,
  }) {
    final rows = _db.select(
      '''
      SELECT board_id, thread_id FROM attachments
      WHERE attachment_id = ? AND source_id = ?
      LIMIT 1;
      ''',
      [attachmentId, sourceId],
    );
    if (rows.isEmpty) return null;
    final boardId = rows.first['board_id'] as String?;
    final threadId = rows.first['thread_id'] as String?;
    if (boardId == null ||
        boardId.isEmpty ||
        threadId == null ||
        threadId.isEmpty) {
      return null;
    }
    return (boardId: boardId, threadId: threadId);
  }

  /// Board thumbnail URL for a downloaded attachment, when still in SQLite.
  String? getAttachmentThumbnailUrl({
    required String attachmentId,
    required String sourceId,
  }) {
    final rows = _db.select(
      '''
      SELECT thumbnail_url FROM attachments
      WHERE attachment_id = ? AND source_id = ?
      LIMIT 1;
      ''',
      [attachmentId, sourceId],
    );
    if (rows.isEmpty) return null;
    final url = rows.first['thumbnail_url'] as String?;
    if (url == null || url.isEmpty) return null;
    return url;
  }

  List<WallMediaEntry> getWallMedia({
    String? boardId,
    String? mediaKind,
    String? orientation, // 'portrait' | 'landscape' | 'square'
  }) {
    final rows = _db.select('''
      SELECT
        m.id,
        m.attachment_id,
        m.source_id,
        m.local_path,
        m.mime_type,
        m.file_size_bytes,
        m.created_at,
        COALESCE(m.width, a.width) AS width,
        COALESCE(m.height, a.height) AS height,
        COALESCE(m.perceptual_hash, a.perceptual_hash) AS perceptual_hash,
        a.board_id,
        a.thread_id,
        a.post_id,
        a.filename,
        a.extension,
        a.media_kind,
        a.thumbnail_url
      FROM media_files m
      LEFT JOIN attachments a
        ON a.attachment_id = m.attachment_id AND a.source_id = m.source_id
      ORDER BY m.created_at DESC;
    ''');

    final entries = <WallMediaEntry>[];
    for (final r in rows) {
      final bId = (r['board_id'] as String?) ?? '';
      if (boardId != null && boardId.isNotEmpty && bId != boardId) continue;

      final mime = (r['mime_type'] as String?) ?? '';
      final kind =
          (r['media_kind'] as String?) ??
          (mime.startsWith('video/') ? 'video' : 'image');
      if (mediaKind != null && mediaKind.isNotEmpty && kind != mediaKind) {
        continue;
      }

      final w = r['width'] as int?;
      final h = r['height'] as int?;
      if (orientation != null &&
          orientation.isNotEmpty &&
          w != null &&
          h != null) {
        if (orientation == 'portrait' && w >= h) continue;
        if (orientation == 'landscape' && w <= h) continue;
        if (orientation == 'square' && (w - h).abs() > (w * 0.1)) continue;
      }

      final thumb = r['thumbnail_url'] as String?;
      entries.add(
        WallMediaEntry(
          id: r['id'] as String,
          attachmentId: r['attachment_id'] as String,
          sourceId: r['source_id'] as String,
          boardId: bId,
          threadId: (r['thread_id'] as String?) ?? '',
          postId: (r['post_id'] as String?) ?? '',
          filename: (r['filename'] as String?) ?? r['attachment_id'] as String,
          extension: (r['extension'] as String?) ?? '',
          localPath: r['local_path'] as String,
          mimeType: mime,
          mediaKind: kind,
          fileSizeBytes: r['file_size_bytes'] as int,
          width: w,
          height: h,
          perceptualHash: r['perceptual_hash'] as String?,
          thumbnailUrl: (thumb != null && thumb.isNotEmpty) ? thumb : null,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            r['created_at'] as int,
          ),
        ),
      );
    }
    return entries;
  }

  List<FilterRuleRecord> getFilterRules() {
    final rows = _db.select(
      'SELECT * FROM filter_rules ORDER BY created_at DESC;',
    );
    return rows
        .map(
          (r) => FilterRuleRecord(
            id: r['id'] as String,
            pattern: r['pattern'] as String,
            kind: r['kind'] as String,
            dimOnly: (r['dim_only'] as int) == 1,
            enabled: (r['enabled'] as int) == 1,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              r['created_at'] as int,
            ),
          ),
        )
        .toList();
  }

  void upsertFilterRule(FilterRuleRecord rule) {
    _db.execute(
      '''
      INSERT INTO filter_rules (id, pattern, kind, dim_only, enabled, created_at)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        pattern = excluded.pattern,
        kind = excluded.kind,
        dim_only = excluded.dim_only,
        enabled = excluded.enabled;
      ''',
      [
        rule.id,
        rule.pattern,
        rule.kind,
        rule.dimOnly ? 1 : 0,
        rule.enabled ? 1 : 0,
        rule.createdAt.millisecondsSinceEpoch,
      ],
    );
  }

  void deleteFilterRule(String id) {
    _db.execute('DELETE FROM filter_rules WHERE id = ?;', [id]);
  }
}

/// Saved images with a hash, held in memory to find look-alikes.
class PerceptualHashIndex {
  const PerceptualHashIndex._(this._images);

  final List<({String hash, PerceptualMatch match})> _images;

  /// Threads with an image that looks like [hash], one match per thread.
  List<PerceptualMatch> findThreads(
    String hash, {
    String? excludeThreadScopedId,
    int maxHammingDistance = 6,
  }) {
    if (hash.length != 16) return const [];
    final matches = <PerceptualMatch>[];
    final seenThreads = <String>{};
    for (final image in _images) {
      final distance = OrbixaDatabase.hammingDistanceHex64(hash, image.hash);
      if (distance > maxHammingDistance) continue;
      final match = image.match;
      final thread = '${match.sourceId}/${match.boardId}/${match.threadId}';
      if (thread == excludeThreadScopedId || !seenThreads.add(thread)) continue;
      matches.add(
        PerceptualMatch(
          sourceId: match.sourceId,
          boardId: match.boardId,
          threadId: match.threadId,
          postId: match.postId,
          attachmentId: match.attachmentId,
          threadTitle: match.threadTitle,
          hammingDistance: distance,
        ),
      );
    }
    return matches;
  }
}

class PerceptualMatch {
  const PerceptualMatch({
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.postId,
    required this.attachmentId,
    required this.threadTitle,
    required this.hammingDistance,
  });

  final String sourceId;
  final String boardId;
  final String threadId;
  final String postId;
  final String attachmentId;
  final String threadTitle;
  final int hammingDistance;
}

class WallMediaEntry {
  const WallMediaEntry({
    required this.id,
    required this.attachmentId,
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.postId,
    required this.filename,
    required this.extension,
    required this.localPath,
    required this.mimeType,
    required this.mediaKind,
    required this.fileSizeBytes,
    this.width,
    this.height,
    this.perceptualHash,
    this.thumbnailUrl,
    required this.createdAt,
  });

  final String id;
  final String attachmentId;
  final String sourceId;
  final String boardId;
  final String threadId;
  final String postId;
  final String filename;
  final String extension;
  final String localPath;
  final String mimeType;
  final String mediaKind;
  final int fileSizeBytes;
  final int? width;
  final int? height;
  final String? perceptualHash;
  final String? thumbnailUrl;
  final DateTime createdAt;

  double get aspectRatio {
    if (width != null && height != null && width! > 0 && height! > 0) {
      return width! / height!;
    }
    return 1.0;
  }
}

class FilterRuleRecord {
  const FilterRuleRecord({
    required this.id,
    required this.pattern,
    required this.kind,
    this.dimOnly = true,
    this.enabled = true,
    required this.createdAt,
  });

  final String id;
  final String pattern;
  final String kind; // 'keyword' | 'regex' | 'filename' | 'phash'
  final bool dimOnly;
  final bool enabled;
  final DateTime createdAt;

  FilterRuleRecord copyWith({
    String? pattern,
    String? kind,
    bool? dimOnly,
    bool? enabled,
  }) {
    return FilterRuleRecord(
      id: id,
      pattern: pattern ?? this.pattern,
      kind: kind ?? this.kind,
      dimOnly: dimOnly ?? this.dimOnly,
      enabled: enabled ?? this.enabled,
      createdAt: createdAt,
    );
  }
}
