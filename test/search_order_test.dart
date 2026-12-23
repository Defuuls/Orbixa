import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';

void main() {
  late OrbixaDatabase db;
  setUp(() => db = OrbixaDatabase.openInMemory());
  tearDown(() => db.close());

  Post post(int id, {String? subject, String text = '', int day = 1}) => Post(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '1',
    postId: '$id',
    timestamp: DateTime(2026, 12, day),
    subject: subject,
    commentText: text,
  );
  List<String> ids(String query, SearchOrder order, {int limit = 50}) => [
    for (final hit in db.searchPosts(query, order: order, limit: limit))
      hit.postId,
  ];

  test('Top puts a title match before a passing mention', () {
    db.indexPosts([
      post(1, text: 'I once saw a keyboard in a shop.', day: 20),
      post(2, subject: 'Keyboard general', text: 'Post yours.', day: 2),
    ]);
    expect(ids('keyboard', SearchOrder.top), ['2', '1']);
  });

  test('Latest puts the newest post first, however well it matches', () {
    db.indexPosts([
      post(1, text: 'keyboard', day: 3),
      post(2, subject: 'Keyboard general', text: 'keyboard', day: 2),
      post(3, text: 'A long post that mentions a keyboard once.', day: 9),
    ]);
    expect(ids('keyboard', SearchOrder.latest), ['3', '1', '2']);
  });

  test('equally good matches are sorted newest first', () {
    db.indexPosts([
      for (final day in [4, 9, 1]) post(day, text: 'same words', day: day),
    ]);
    expect(ids('same', SearchOrder.top), ['9', '4', '1']);
  });

  test('the limit keeps the best and the newest, not the first saved', () {
    db.indexPosts([
      for (var i = 1; i <= 28; i++) post(i, text: 'zebra $i', day: i),
      post(99, subject: 'Zebra', text: 'zebra zebra', day: 1),
    ]);
    expect(ids('zebra', SearchOrder.top, limit: 1), ['99']);
    expect(ids('zebra', SearchOrder.latest, limit: 3), ['28', '27', '26']);
  });

  test('a hit says when it was posted and marks the words found', () {
    db.indexPosts([post(1, text: 'My home server is quiet', day: 5)]);
    final hit = db.searchPosts('serv').single;
    expect(hit.postedAt, DateTime(2026, 12, 5));
    expect(
      hit.snippet,
      'My home ${SearchHit.matchStart}server${SearchHit.matchEnd} is quiet',
    );
    expect(hit.threadId, '1');
  });

  test('odd characters in a query match nothing instead of failing', () {
    db.indexPosts([post(1, text: 'plain words')]);
    for (final query in ['"', '*', 'AND', '(', 'a:b', "'; DROP", 'subject:']) {
      for (final order in SearchOrder.values) {
        expect(() => db.searchPosts(query, order: order), returnsNormally);
      }
    }
  });
}
