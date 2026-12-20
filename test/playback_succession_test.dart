import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/features/media/video_playback_controller.dart';

void main() {
  test(
    'quick succession plays every clip and leaves no gap after a failure',
    () async {
      final queue = PlaybackTurnQueue();
      const count = 40;
      const failed = {5, 17, 28};
      final played = <int>[];

      final turns = <Future<bool>>[];
      for (var i = 0; i < count; i++) {
        final index = i;
        turns.add(
          queue
              .run(() async {
                await Future<void>.delayed(Duration.zero);
                if (failed.contains(index)) {
                  throw StateError('clip $index failed');
                }
                played.add(index);
              })
              .then((_) => true)
              .catchError((Object _) => false),
        );
      }

      final results = await Future.wait(turns);
      expect(results.where((ok) => !ok), hasLength(failed.length));
      expect(played, [
        for (var i = 0; i < count; i++)
          if (!failed.contains(i)) i,
      ]);

      for (var i = 1; i < played.length; i++) {
        final step = played[i] - played[i - 1];
        expect(step, greaterThan(0));
        expect(step, lessThanOrEqualTo(2));
      }
    },
  );

  test('a burst started together still finishes in order', () async {
    final queue = PlaybackTurnQueue();
    final played = <int>[];
    final turns = List.generate(25, (index) {
      return queue.run(() async {
        played.add(index);
      });
    });
    await Future.wait(turns);
    expect(played, List.generate(25, (index) => index));
  });
}
