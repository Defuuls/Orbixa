import 'package:sqlite3/sqlite3.dart';

/// SQLite schema & migrations for Orbixa (all 14 planned tables + FTS5).
class OrbixaSchema {
  static const int currentVersion = 6;

  static void migrate(Database db) {
    db.execute('PRAGMA foreign_keys = ON;');
    final versionRow = db.select('PRAGMA user_version;').first;
    final current = versionRow.values.first as int? ?? 0;

    if (current < 1) {
      _createV1(db);
    }
    if (current < 2) {
      _migrateV2(db);
    }
    if (current < 3) {
      _migrateV3(db);
    }
    if (current < 4) {
      _migrateV4(db);
    }
    if (current < 5) {
      _migrateV5(db);
    }
    if (current < 6) {
      _migrateV6(db);
    }
    if (current < currentVersion) {
      db.execute('PRAGMA user_version = $currentVersion;');
    }
  }

  static void _createV1(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS sources (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        base_url TEXT NOT NULL,
        software_type TEXT NOT NULL,
        plugin_id TEXT NOT NULL,
        capabilities TEXT NOT NULL DEFAULT '',
        health_state TEXT NOT NULL DEFAULT 'unknown',
        last_verified_at INTEGER,
        supports_archives INTEGER NOT NULL DEFAULT 0,
        requires_auth INTEGER NOT NULL DEFAULT 0,
        is_enabled INTEGER NOT NULL DEFAULT 1
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS plugins (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        version TEXT NOT NULL,
        description TEXT NOT NULL,
        software_type TEXT NOT NULL,
        supported_domains TEXT NOT NULL,
        capabilities TEXT NOT NULL,
        is_built_in INTEGER NOT NULL DEFAULT 1,
        is_enabled INTEGER NOT NULL DEFAULT 1
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS boards (
        scoped_id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        board_id TEXT NOT NULL,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        is_nsfw INTEGER NOT NULL DEFAULT 0,
        pages INTEGER NOT NULL DEFAULT 10,
        threads_per_page INTEGER NOT NULL DEFAULT 15,
        supports_catalog INTEGER NOT NULL DEFAULT 1,
        supports_archive INTEGER NOT NULL DEFAULT 0
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_boards_source ON boards(source_id);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS threads (
        scoped_id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        board_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        subject TEXT,
        reply_count INTEGER NOT NULL DEFAULT 0,
        image_count INTEGER NOT NULL DEFAULT 0,
        is_sticky INTEGER NOT NULL DEFAULT 0,
        is_locked INTEGER NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0,
        last_modified INTEGER
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_threads_board ON threads(source_id, board_id);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS posts (
        scoped_id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        board_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        post_id TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        author TEXT NOT NULL DEFAULT 'Anonymous',
        tripcode TEXT,
        subject TEXT,
        comment_raw TEXT NOT NULL DEFAULT '',
        comment_text TEXT NOT NULL DEFAULT '',
        reply_to_ids TEXT NOT NULL DEFAULT '',
        is_op INTEGER NOT NULL DEFAULT 0,
        country_code TEXT,
        poster_id TEXT
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_posts_thread ON posts(source_id, board_id, thread_id);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS attachments (
        scoped_id TEXT PRIMARY KEY,
        attachment_id TEXT NOT NULL,
        source_id TEXT NOT NULL,
        board_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        post_id TEXT NOT NULL,
        filename TEXT NOT NULL,
        extension TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        media_url TEXT NOT NULL,
        thumbnail_url TEXT,
        file_size_bytes INTEGER NOT NULL DEFAULT 0,
        width INTEGER,
        height INTEGER,
        duration_seconds REAL,
        md5_hash TEXT,
        sha256_hash TEXT,
        media_kind TEXT NOT NULL DEFAULT 'unknown',
        is_spoiler INTEGER NOT NULL DEFAULT 0
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attachments_post ON attachments(source_id, board_id, thread_id, post_id);',
    );
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attachments_hash ON attachments(sha256_hash);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS media_files (
        id TEXT PRIMARY KEY,
        attachment_id TEXT NOT NULL,
        source_id TEXT NOT NULL,
        local_path TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        file_size_bytes INTEGER NOT NULL,
        sha256_hash TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        width INTEGER,
        height INTEGER,
        exported_to_gallery INTEGER NOT NULL DEFAULT 0
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_media_files_sha256 ON media_files(sha256_hash);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS archives (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        base_url TEXT NOT NULL,
        supported_source_ids TEXT NOT NULL DEFAULT '',
        supported_software_types TEXT NOT NULL DEFAULT '',
        is_available INTEGER NOT NULL DEFAULT 1,
        last_checked_at INTEGER
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS archive_snapshots (
        snapshot_id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        board_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        captured_at INTEGER NOT NULL,
        mode TEXT NOT NULL,
        post_count INTEGER NOT NULL,
        attachment_count INTEGER NOT NULL,
        archive_source_id TEXT,
        storage_path TEXT,
        sha256_manifest TEXT,
        title TEXT NOT NULL DEFAULT '',
        posts_json TEXT NOT NULL DEFAULT '[]'
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_snapshots_thread ON archive_snapshots(source_id, board_id, thread_id, captured_at);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS downloads (
        id TEXT PRIMARY KEY,
        attachment_id TEXT NOT NULL,
        source_id TEXT NOT NULL,
        board_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        post_id TEXT NOT NULL,
        url TEXT NOT NULL,
        destination_path TEXT NOT NULL,
        filename TEXT NOT NULL,
        status TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        bytes_received INTEGER NOT NULL DEFAULT 0,
        total_bytes INTEGER,
        supports_range INTEGER NOT NULL DEFAULT 0,
        etag TEXT,
        sha256_hash TEXT,
        retry_count INTEGER NOT NULL DEFAULT 0,
        error_message TEXT
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_downloads_status ON downloads(status, created_at);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS favorites (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        source_id TEXT NOT NULL,
        board_id TEXT NOT NULL,
        thread_id TEXT,
        post_id TEXT,
        title TEXT NOT NULL,
        subtitle TEXT NOT NULL DEFAULT '',
        thumbnail_url TEXT,
        created_at INTEGER NOT NULL
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS browsing_history (
        id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        board_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        title TEXT NOT NULL,
        visited_at INTEGER NOT NULL,
        last_read_post_id TEXT,
        thumbnail_url TEXT
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_history_visited ON browsing_history(visited_at DESC);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS verification_results (
        attachment_id TEXT PRIMARY KEY,
        url TEXT NOT NULL,
        state TEXT NOT NULL,
        checked_at INTEGER NOT NULL,
        http_status INTEGER,
        redirect_destination TEXT,
        content_type TEXT,
        file_signature TEXT,
        content_length INTEGER,
        is_safe INTEGER NOT NULL DEFAULT 1,
        error_message TEXT
      );
    ''');

    db.execute('''
      CREATE VIRTUAL TABLE IF NOT EXISTS search_index USING fts5(
        scoped_id UNINDEXED,
        source_id UNINDEXED,
        board_id UNINDEXED,
        thread_id UNINDEXED,
        post_id UNINDEXED,
        subject,
        author,
        comment_text,
        filenames
      );
    ''');
  }

  static void _migrateV2(Database db) {
    db.execute('DROP TABLE IF EXISTS search_index;');
    db.execute('''
      CREATE VIRTUAL TABLE search_index USING fts5(
        scoped_id UNINDEXED,
        source_id UNINDEXED,
        board_id UNINDEXED,
        thread_id UNINDEXED,
        post_id UNINDEXED,
        subject,
        author,
        comment_text,
        filenames
      );
    ''');
    db.execute('''
      INSERT INTO search_index (
        scoped_id, source_id, board_id, thread_id, post_id,
        subject, author, comment_text, filenames
      )
      SELECT
        p.scoped_id,
        p.source_id,
        p.board_id,
        p.thread_id,
        p.post_id,
        COALESCE(NULLIF(p.subject, ''), t.subject, ''),
        p.author,
        p.comment_text,
        COALESCE(
          (
            SELECT GROUP_CONCAT(
              CASE
                WHEN a.extension = '' THEN a.filename
                ELSE a.filename || '.' || a.extension
              END,
              ' '
            )
            FROM attachments a
            WHERE a.source_id = p.source_id
              AND a.board_id = p.board_id
              AND a.thread_id = p.thread_id
              AND a.post_id = p.post_id
          ),
          ''
        )
      FROM posts p
      LEFT JOIN threads t
        ON t.source_id = p.source_id
       AND t.board_id = p.board_id
       AND t.thread_id = p.thread_id;
    ''');
  }

  static void _migrateV3(Database db) {
    final cols = db.select('PRAGMA table_info(media_files);');
    final hasCol = cols.any((r) => r['name'] == 'last_accessed_at');
    if (!hasCol) {
      db.execute(
        'ALTER TABLE media_files ADD COLUMN last_accessed_at INTEGER;',
      );
      db.execute(
        'UPDATE media_files SET last_accessed_at = created_at WHERE last_accessed_at IS NULL;',
      );
    }
  }

  static void _migrateV4(Database db) {
    final mediaCols = db.select('PRAGMA table_info(media_files);');
    if (!mediaCols.any((r) => r['name'] == 'perceptual_hash')) {
      db.execute('ALTER TABLE media_files ADD COLUMN perceptual_hash TEXT;');
    }
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_media_files_phash ON media_files(perceptual_hash);',
    );

    final attCols = db.select('PRAGMA table_info(attachments);');
    if (!attCols.any((r) => r['name'] == 'perceptual_hash')) {
      db.execute('ALTER TABLE attachments ADD COLUMN perceptual_hash TEXT;');
    }
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attachments_phash ON attachments(perceptual_hash);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS filter_rules (
        id TEXT PRIMARY KEY,
        pattern TEXT NOT NULL,
        kind TEXT NOT NULL DEFAULT 'keyword',
        dim_only INTEGER NOT NULL DEFAULT 1,
        enabled INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL
      );
    ''');
  }

  /// Indexes media by attachment. The thread page looks up every image this
  /// way, and without an index each lookup scans the whole table.
  static void _migrateV5(Database db) {
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attachments_attachment ON attachments(attachment_id, source_id);',
    );
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_media_files_attachment ON media_files(attachment_id, source_id);',
    );
  }

  static void _migrateV6(Database db) {
    final cols = db.select('PRAGMA table_info(browsing_history);');
    if (!cols.any((r) => r['name'] == 'thumbnail_url')) {
      db.execute('ALTER TABLE browsing_history ADD COLUMN thumbnail_url TEXT;');
    }
  }
}
