import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/threads/seen_media.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/features/threads/thread_view.dart';

import 'support/counting_database.dart';

const _hash = '00000000ffffffff';
// Two bits away from [_hash], which still counts as the same picture.
const _similarHash = '00000000fffffffc';
const _otherHash = 'ffffffff00000000';

Post _post(
  int id, {
  String threadId = '1',
  String text = '',
  String? subject,
  String author = 'Anonymous',
  String? tripcode,
  String? posterId,
  List<int> replyTo = const [],
  List<String> images = const [],
}) => Post(
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: threadId,
  postId: '$id',
  timestamp: DateTime(2026, 12, 23),
  author: author,
  tripcode: tripcode,
  posterId: posterId,
  subject: subject,
  commentText: text,
  isOp: '$id' == threadId,
  replyToIds: [for (final r in replyTo) '$r'],
  attachments: [
    for (final image in images)
      Attachment(
        attachmentId: image,
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: threadId,
        postId: '$id',
        filename: image,
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: 'https://i.4cdn.org/g/$image.png',
        mediaKind: MediaKind.image,
      ),
  ],
);

Thread _thread(List<Post> posts) => Thread(
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: posts.first.threadId,
  subject: 'Thread ${posts.first.threadId}',
  opPost: posts.first,
  posts: posts,
);

FilterRuleRecord _rule(
  String kind,
  String pattern, {
  bool dimOnly = false,
  bool enabled = true,
}) => FilterRuleRecord(
  id: '$kind:$pattern',
  kind: kind,
  pattern: pattern,
  dimOnly: dimOnly,
  enabled: enabled,
  createdAt: DateTime(2026, 12, 23),
);

ThreadView _view(
  List<Post> posts, {
  List<String> muted = const [],
  List<FilterRuleRecord> rules = const [],
  bool dimDuplicates = false,
  Map<String, String> hashes = const {},
}) => ThreadView(
  thread: _thread(posts),
  mutedKeywords: muted,
  filterRules: rules,
  dimDuplicates: dimDuplicates,
  hashOf: (attachment) => hashes[attachment.attachmentId],
);

List<String> _ids(List<Post> posts) => [for (final p in posts) p.postId];

void _save(OrbixaDatabase db, Thread thread, Map<String, String> hashes) {
  db.cacheThread(thread);
  hashes.forEach(
    (id, hash) => db.updateMediaPerceptualHash(
      attachmentId: id,
      sourceId: 'fourchan',
      perceptualHash: hash,
    ),
  );
}

void main() {
  group('muted words', () {
    final post = _post(
      1,
      author: 'Alice',
      tripcode: '!Trip',
      posterId: 'AbC1',
      subject: 'Server racks',
      text: 'Hello World',
    );

    for (final word in ['alice', '!trip', 'RACKS', ' world ', 'abc1']) {
      test('"$word" mutes the post', () {
        expect(isPostMuted(post, [word]), isTrue);
      });
    }

    test('part of a poster id, blanks and other words do not', () {
      expect(isPostMuted(post, ['abc', '', '  ', 'nothing']), isFalse);
      expect(isPostMuted(post, const []), isFalse);
    });
  });

  group('filter rules', () {
    final post = _post(
      1,
      subject: 'Server racks',
      text: 'Hello World 42',
      images: ['cat'],
    );
    String? hashOf(Attachment a) => _hash.toUpperCase();
    bool matches(FilterRuleRecord rule) =>
        matchesFilterRule(post, rule, hashOf);

    test('match by text, pattern, file name and picture', () {
      expect(matches(_rule('keyword', 'WORLD')), isTrue);
      expect(matches(_rule('keyword', 'racks')), isTrue);
      expect(matches(_rule('regex', r'\d{2}$')), isTrue);
      expect(matches(_rule('regex', '^server')), isTrue);
      expect(matches(_rule('filename', 'CAT.png')), isTrue);
      expect(matches(_rule('phash', _similarHash)), isTrue);
    });

    test('do not match anything else', () {
      expect(matches(_rule('keyword', 'cat')), isFalse);
      expect(matches(_rule('regex', r'\d{3}')), isFalse);
      expect(matches(_rule('filename', 'dog')), isFalse);
      expect(matches(_rule('phash', _otherHash)), isFalse);
    });

    test('are ignored when invalid, empty or turned off', () {
      expect(matches(_rule('regex', '(')), isFalse);
      expect(matches(_rule('keyword', '  ')), isFalse);
      expect(matches(_rule('keyword', 'world', enabled: false)), isFalse);
      expect(
        matchesFilterRule(post, _rule('phash', _hash), (_) => null),
        isFalse,
      );
    });
  });

  group('ThreadView', () {
    // 1 ← 2 ← 3, and 4 apart. 2 and 4 quote each other in a loop with 3.
    final posts = [
      _post(1, text: 'start'),
      _post(2, text: 'second', replyTo: [1, 3], images: ['a']),
      _post(3, text: 'third', replyTo: [2]),
      _post(4, text: 'fourth', images: ['b', 'c']),
    ];

    test('follows a reply chain, even when posts quote each other', () {
      final view = _view(posts);
      expect(view.repliesTo['2'], ['3']);
      expect(view.replyChain('1'), {'1', '2', '3'});
      expect(view.replyChain('3'), {'2', '3'});
      expect(view.replyChain('4'), {'4'});
    });

    test('combines hiding, the reply chain and media only', () {
      final view = _view(posts, muted: ['third']);
      expect(_ids(view.visiblePosts()), ['1', '2', '4']);
      expect(_ids(view.visiblePosts(showHidden: true)), ['1', '2', '3', '4']);
      expect(_ids(view.visiblePosts(mediaOnly: true)), ['2', '4']);
      expect(_ids(view.visiblePosts(chainRootPostId: '1')), ['1', '2']);
      expect(_ids(view.visiblePosts(chainRootPostId: '1', mediaOnly: true)), [
        '2',
      ]);
    });

    test('tells rules that dim from rules and words that hide', () {
      final view = _view(
        posts,
        rules: [_rule('keyword', 'second', dimOnly: true)],
        muted: ['third'],
      );
      expect(view.dimmedPostIds, {'2'});
      expect(view.hiddenPostIds, {'3'});
      expect(view.hiddenByRule, isFalse);
      expect(
        _view(posts, rules: [_rule('keyword', 'fourth')]).hiddenByRule,
        isTrue,
      );
    });

    test('marks only the later copy of a picture, when asked', () {
      const hashes = {'a': _hash, 'b': _similarHash, 'c': _otherHash};
      final a = posts[1].attachments.single;
      final [b, c] = posts[3].attachments;

      final view = _view(posts, dimDuplicates: true, hashes: hashes);
      expect([a, b, c].map(view.isDuplicate), [false, true, false]);
      expect(_view(posts, hashes: hashes).isDuplicate(b), isFalse);
    });
  });

  group('SeenMedia', () {
    late ReadCounter counter;
    late OrbixaDatabase db;
    final thread = _thread([
      _post(1, images: ['a']),
      _post(2, images: ['b']),
    ]);
    final a = thread.posts[0].attachments.single;
    final b = thread.posts[1].attachments.single;

    setUp(() {
      counter = ReadCounter();
      db = counter.database;
      addTearDown(db.close);
      _save(db, thread, {'a': _hash});
      _save(
        db,
        _thread([
          _post(9, threadId: '9', images: ['z']),
        ]),
        {'z': _similarHash},
      );
    });

    test('finds the same picture in other threads', () {
      final seen = SeenMedia(db, thread);
      expect(seen.hashOf(a), _hash);
      expect(seen.hashOf(b), isNull);
      final match = seen.otherThreads(a).single;
      expect((match.threadId, match.hammingDistance), ('9', 2));
      expect(seen.otherThreads(b), isEmpty);
    });

    test('agrees with the single lookups', () {
      final hashes = db.getMediaPerceptualHashes(
        sourceId: 'fourchan',
        attachmentIds: ['a', 'b', 'z'],
      );
      for (final id in ['a', 'b', 'z']) {
        expect(
          hashes[id],
          db.getMediaPerceptualHash(attachmentId: id, sourceId: 'fourchan'),
        );
      }
    });

    test('prefers the hash of the downloaded file', () {
      db.upsertMediaFile(
        MediaFile(
          id: 'file',
          attachmentId: 'b',
          sourceId: 'fourchan',
          localPath: '/tmp/b.png',
          mimeType: 'image/png',
          fileSizeBytes: 1,
          sha256Hash: 'x',
          createdAt: DateTime(2026, 12, 23),
        ),
      );
      _save(db, thread, {'b': _otherHash});
      expect(SeenMedia(db, thread).hashOf(b), _otherHash);
    });

    test('looks up more images than one query can hold', () {
      final many = [for (var i = 0; i < 1200; i++) 'm$i', 'a'];
      expect(
        db.getMediaPerceptualHashes(sourceId: 'fourchan', attachmentIds: many),
        {'a': _hash},
      );
    });

    test('reads once, until a hash is saved or the thread changes', () {
      final seen = SeenMedia.reuse(null, db, thread);
      seen.otherThreads(a);
      final before = counter.reads;
      seen.otherThreads(a);
      expect(SeenMedia.reuse(seen, db, thread), same(seen));
      expect(counter.reads, before);

      expect(
        SeenMedia.reuse(seen, db, _thread(thread.posts)),
        isNot(same(seen)),
      );
      _save(db, thread, {'b': _otherHash});
      final again = SeenMedia.reuse(seen, db, thread);
      expect(again.hashOf(b), _otherHash);
    });
  });

  testWidgets('redrawing and scrolling a loaded thread reads nothing', (
    tester,
  ) async {
    final counter = ReadCounter();
    final db = counter.database;
    addTearDown(db.close);
    final thread = _thread([
      for (var i = 1; i <= 80; i++)
        _post(i, text: 'Post body $i', images: ['img$i']),
    ]);
    _save(db, thread, {for (var i = 1; i <= 80; i += 2) 'img$i': _hash});
    _save(
      db,
      _thread([
        _post(900, threadId: '900', images: ['z']),
      ]),
      {'z': _hash},
    );

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        threadProvider.overrideWith((_, _) async => thread),
      ],
    );
    addTearDown(container.dispose);
    container.read(selectedThreadSummaryProvider.notifier).state = thread;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SelectedThreadPane())),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    expect(find.text('Seen in 1 other thread'), findsWidgets);

    final reads = await counter.during(() async {
      await tester.drag(find.byType(ListView), const Offset(0, -2500));
      await settle();
      await tester.tap(find.byTooltip('Media only'));
      await settle();
      container.read(dimDuplicatesInThreadProvider.notifier).state = true;
      container.read(highlightedKeywordsProvider.notifier).state = ['body'];
      await settle();
    });
    expect(reads, 0);
  });
}
