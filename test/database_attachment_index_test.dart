import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:sqlite3/sqlite3.dart';

const _hash = '00000000ffffffff';

Thread _threadWithImage() {
  final op = Post(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '100',
    postId: '100',
    timestamp: DateTime(2026, 12, 23),
    commentText: 'Image thread',
    isOp: true,
    attachments: const [
      Attachment(
        attachmentId: 'img1',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '100',
        postId: '100',
        filename: 'photo',
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: 'https://i.4cdn.org/g/img1.png',
        mediaKind: MediaKind.image,
      ),
    ],
  );
  return Thread(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '100',
    opPost: op,
    posts: [op],
  );
}

/// How SQLite plans a lookup by attachment in [table].
String _lookupPlan(Database db, String table) => db
    .select(
      'EXPLAIN QUERY PLAN SELECT perceptual_hash FROM $table '
      'WHERE attachment_id = ? AND source_id = ? '
      'AND perceptual_hash IS NOT NULL LIMIT 1;',
      ['img1', 'fourchan'],
    )
    .map((row) => row['detail'])
    .join('\n');

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('orbixa_index_');
    path = '${dir.path}/orbixa.sqlite';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void expectIndexed() {
    final raw = sqlite3.open(path);
    addTearDown(raw.dispose);
    expect(raw.select('PRAGMA user_version;').single.values.single, 5);
    expect(
      _lookupPlan(raw, 'attachments'),
      contains('idx_attachments_attachment'),
    );
    expect(
      _lookupPlan(raw, 'media_files'),
      contains('idx_media_files_attachment'),
    );
  }

  void seed() {
    final db = OrbixaDatabase.openFile(path);
    db.cacheThread(_threadWithImage());
    db.updateMediaPerceptualHash(
      attachmentId: 'img1',
      sourceId: 'fourchan',
      perceptualHash: _hash,
    );
    db.close();
  }

  test('a new database looks up images by index', () {
    seed();
    expectIndexed();
  });

  test('a version 4 database gains the indexes and keeps its data', () {
    seed();
    final old = sqlite3.open(path);
    old.execute('DROP INDEX idx_attachments_attachment;');
    old.execute('DROP INDEX idx_media_files_attachment;');
    old.execute('PRAGMA user_version = 4;');
    expect(_lookupPlan(old, 'attachments'), isNot(contains('_attachment ')));
    old.dispose();

    final db = OrbixaDatabase.openFile(path);
    expect(
      db.getMediaPerceptualHash(attachmentId: 'img1', sourceId: 'fourchan'),
      _hash,
    );
    expect(db.getCachedThread('fourchan', 'g', '100')?.posts, hasLength(1));
    db.close();
    expectIndexed();

    // Opening again must not run the upgrade twice or fail.
    OrbixaDatabase.openFile(path).close();
    expectIndexed();
  });
}
