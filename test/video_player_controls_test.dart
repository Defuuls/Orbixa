import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:media_kit/media_kit.dart';
import 'package:orbixa/app/orbixa_icons.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/media/orbixa_video_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stands in for libmpv and records what the controls ask of it.
class _FakePlayer implements Player {
  _FakePlayer({this.openError, this.hasPicture = true});

  final Object? openError;
  final bool hasPicture;
  final calls = <String>[];
  final playing = StreamController<bool>.broadcast(sync: true);
  final errors = StreamController<String>.broadcast(sync: true);
  final positions = StreamController<Duration>.broadcast(sync: true);
  final durations = StreamController<Duration>.broadcast(sync: true);
  final tracks = StreamController<Tracks>.broadcast(sync: true);
  var _isPlaying = false;
  var _position = Duration.zero;

  void at(Duration position) {
    _position = position;
    positions.add(position);
  }

  void _setPlaying(bool value) {
    _isPlaying = value;
    playing.add(value);
  }

  @override
  late final PlayerStream stream = _FakeStream(this);

  @override
  PlayerState get state => PlayerState(
    playing: _isPlaying,
    position: _position,
    tracks: Tracks(
      video: [
        VideoTrack.auto(),
        if (hasPicture) const VideoTrack('1', null, null),
      ],
    ),
  );

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    if (openError != null) throw openError!;
    calls.add('open play=$play');
    if (play) _setPlaying(true);
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _setPlaying(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _setPlaying(false);
  }

  @override
  Future<void> playOrPause() => _isPlaying ? pause() : play();

  @override
  Future<void> seek(Duration duration) async {
    calls.add('seek ${duration.inSeconds}');
    at(duration);
  }

  @override
  Future<void> setVolume(double volume) async =>
      calls.add('volume ${volume.round()}');

  @override
  Future<void> setRate(double rate) async => calls.add('rate $rate');

  @override
  Future<void> setPlaylistMode(PlaylistMode playlistMode) async =>
      calls.add('mode ${playlistMode.name}');

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> dispose() async => calls.add('dispose');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStream implements PlayerStream {
  _FakeStream(this._player);

  final _FakePlayer _player;

  @override
  Stream<bool> get playing => _player.playing.stream;
  @override
  Stream<String> get error => _player.errors.stream;
  @override
  Stream<Duration> get position => _player.positions.stream;
  @override
  Stream<Duration> get duration => _player.durations.stream;
  @override
  Stream<Tracks> get tracks => _player.tracks.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// A local file skips the DNS check that remote videos get.
Attachment _clip({String id = 'clip', String extension = 'webm'}) => Attachment(
  attachmentId: id,
  postId: '1',
  sourceId: 'test',
  boardId: 'g',
  threadId: '1',
  filename: id,
  extension: extension,
  mimeType: extension == 'webm' ? 'video/webm' : 'image/png',
  mediaUrl: 'file:///tmp/$id.$extension',
);

void main() {
  late List<_FakePlayer> players;
  late _FakePlayer Function() createPlayer;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    players = [];
    createPlayer = _FakePlayer.new;
  });

  /// Lets the start delay, the player queue and the first frame finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  late ProviderContainer container;

  Widget app(Widget? player) => UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: Scaffold(body: player)),
  );

  Future<void> show(WidgetTester tester, Widget player) async {
    container = ProviderContainer(
      overrides: [
        videoPlaybackFactoryProvider.overrideWithValue(({
          required hardwareDecode,
        }) {
          final player = createPlayer();
          players.add(player);
          return (player: player, picture: const SizedBox.expand());
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(app(player));
    await settle(tester);
  }

  /// Removes the player, so that no timer outlives the test.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(app(null));
    await settle(tester);
  }

  testWidgets('waits for a tap when it does not start by itself', (
    tester,
  ) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip()));
    expect(players, isEmpty);
    expect(find.textContaining('Tap to play'), findsOneWidget);

    await tester.tap(find.byIcon(OrbixaIcons.playCircle));
    await settle(tester);
    expect(players.single.calls, contains('open play=true'));
    expect(find.byTooltip('Pause'), findsOneWidget);
    await close(tester);
  });

  testWidgets('pinned-size controls stay inside a narrow window', (
    tester,
  ) async {
    await show(
      tester,
      SizedBox(
        width: 168,
        height: 132,
        child: OrbixaVideoPlayer(attachment: _clip(), autoPlay: true),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Mute'), findsOneWidget);
    expect(find.byTooltip('Loop Off'), findsNothing);
    expect(find.byTooltip('Playback Speed'), findsNothing);
    await close(tester);
  });

  testWidgets('pauses and plays', (tester) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(players.single.calls.last, 'pause');

    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(players.single.calls.last, 'play');
    expect(find.byTooltip('Pause'), findsOneWidget);
    await close(tester);
  });

  testWidgets('mutes, and remembers it for the next video', (tester) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    expect(players.single.calls, contains('volume 100'));

    await tester.tap(find.byTooltip('Mute'));
    await tester.pump();
    expect(players.single.calls.last, 'volume 0');
    expect(container.read(videoMutedProvider), isTrue);

    await tester.tap(find.byTooltip('Unmute'));
    await tester.pump();
    expect(players.single.calls.last, 'volume 100');
    expect(container.read(videoMutedProvider), isFalse);
    await close(tester);
  });

  testWidgets('turns looping off and on', (tester) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    expect(players.single.calls, contains('mode loop'));

    await tester.tap(find.byTooltip('Loop On'));
    await tester.pump();
    expect(players.single.calls.last, 'mode single');

    await tester.tap(find.byTooltip('Loop Off'));
    await tester.pump();
    expect(players.single.calls.last, 'mode loop');
    await close(tester);
  });

  testWidgets('answers the space, M and L keys', (tester) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(players.single.calls.last, 'pause');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    expect(players.single.calls.last, 'volume 0');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    expect(players.single.calls.last, 'mode single');
    await close(tester);
  });

  testWidgets('changes the playback speed', (tester) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    await tester.tap(find.byTooltip('Playback Speed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('1.5x').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(players.single.calls, contains('rate 1.5'));
    expect(find.text('1.5x'), findsOneWidget);
    await close(tester);
  });

  testWidgets('dragging the timeline seeks once, when released', (
    tester,
  ) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    final player = players.single;
    player.durations.add(const Duration(seconds: 100));
    player.at(const Duration(seconds: 10));
    await tester.pump();
    expect(find.text('00:10'), findsOneWidget);
    expect(find.text('01:40'), findsOneWidget);

    final slider = tester.getRect(find.byType(Slider));
    final drag = await tester.startGesture(slider.center);
    await drag.moveBy(const Offset(60, 0));
    await tester.pump();
    // The clip keeps playing, but the handle stays under the finger.
    player.at(const Duration(seconds: 11));
    await tester.pump();
    expect(find.text('00:11'), findsNothing);
    expect(player.calls.where((c) => c.startsWith('seek')), isEmpty);

    await drag.up();
    await tester.pump();
    final seeks = player.calls.where((c) => c.startsWith('seek')).toList();
    expect(seeks, hasLength(1));
    expect(int.parse(seeks.single.split(' ').last), greaterThan(50));
    await close(tester);
  });

  testWidgets('hides the controls while playing, and a tap brings them back', (
    tester,
  ) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    expect(find.byTooltip('Mute'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.byTooltip('Mute'), findsNothing);

    await tester.tapAt(tester.getCenter(find.byType(OrbixaVideoPlayer)));
    await tester.pump();
    expect(find.byTooltip('Mute'), findsOneWidget);

    // Paused controls stay.
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump(const Duration(seconds: 4));
    expect(find.byTooltip('Mute'), findsOneWidget);
    await close(tester);
  });

  testWidgets('resumes where the clip was left, and frees the player', (
    tester,
  ) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    players.single.durations.add(const Duration(seconds: 100));
    players.single.at(const Duration(seconds: 42));
    await tester.pump();
    await close(tester);
    expect(players.single.calls, containsAllInOrder(['stop', 'dispose']));

    await tester.pumpWidget(
      app(OrbixaVideoPlayer(attachment: _clip(), autoPlay: true)),
    );
    await settle(tester);
    expect(
      players.last.calls,
      containsAllInOrder(['open play=false', 'seek 42', 'play']),
    );
    await close(tester);
  });

  testWidgets('a finished clip starts over next time', (tester) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    players.single.durations.add(const Duration(seconds: 100));
    players.single.at(const Duration(seconds: 100));
    await tester.pump();
    await close(tester);
    expect(
      container.read(videoPlaybackRegistryProvider).getSavedPosition('clip'),
      Duration.zero,
    );
  });

  testWidgets('reports the end of a clip once', (tester) async {
    var completed = 0;
    await show(
      tester,
      OrbixaVideoPlayer(
        attachment: _clip(),
        autoPlay: true,
        advanceOnComplete: true,
        onCompleted: () => completed++,
      ),
    );
    final player = players.single;
    expect(player.calls, contains('mode single'));
    player.durations.add(const Duration(seconds: 10));
    player.at(const Duration(seconds: 5));
    expect(completed, 0);
    player.at(const Duration(milliseconds: 9900));
    player.at(const Duration(seconds: 10));
    expect(completed, 1);
    await close(tester);
  });

  testWidgets('pauses in the background and continues afterwards', (
    tester,
  ) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(players.single.calls.last, 'pause');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(players.single.calls.last, 'play');
    await close(tester);
  });

  testWidgets('a playback error can be retried', (tester) async {
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    players.single.errors.add('Connection lost');
    await settle(tester);
    expect(find.text('Connection lost'), findsOneWidget);
    expect(players.single.calls.last, 'dispose');

    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(players, hasLength(2));
    expect(find.byTooltip('Pause'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a clip that fails to open shows an error', (tester) async {
    createPlayer = () => _FakePlayer(openError: StateError('no'));
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    expect(find.text('Retry'), findsOneWidget);
    expect(players.single.calls.last, 'dispose');
    await close(tester);
  });

  testWidgets('a clip without a picture says so', (tester) async {
    createPlayer = () => _FakePlayer(hasPicture: false);
    await show(tester, OrbixaVideoPlayer(attachment: _clip(), autoPlay: true));
    await tester.pump(const Duration(seconds: 9));
    // Cancelling a stream finishes outside the fake clock.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settle(tester);
    expect(find.textContaining('No playable video track'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a format it cannot play never creates a player', (tester) async {
    await show(
      tester,
      OrbixaVideoPlayer(attachment: _clip(extension: 'png'), autoPlay: true),
    );
    expect(find.textContaining('Unsupported format'), findsOneWidget);
    expect(players, isEmpty);
    await close(tester);
  });

  testWidgets('the viewer timeline stays above the filmstrip and seeks', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        videoPlaybackFactoryProvider.overrideWithValue(({
          required hardwareDecode,
        }) {
          final player = createPlayer();
          players.add(player);
          return (player: player, picture: const SizedBox.expand());
        }),
      ],
    );
    addTearDown(container.dispose);

    const video = Attachment(
      attachmentId: 'scene',
      postId: '1',
      sourceId: 'test',
      boardId: 'g',
      threadId: '1',
      filename: 'scene',
      extension: 'webm',
      mimeType: 'video/webm',
      mediaUrl: 'file:///tmp/scene.webm',
      mediaKind: MediaKind.video,
    );
    final still = Attachment(
      attachmentId: 'still',
      postId: '2',
      sourceId: 'test',
      boardId: 'g',
      threadId: '1',
      filename: 'still',
      extension: 'png',
      mimeType: 'image/png',
      mediaUrl: 'file:///tmp/still.png',
      mediaKind: MediaKind.image,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: MediaViewerScreen(attachments: [video, still]),
        ),
      ),
    );
    await settle(tester);
    // The filmstrip height is measured after the first layout.
    await tester.pump();
    players.single.durations.add(const Duration(seconds: 100));
    players.single.at(const Duration(seconds: 10));
    await tester.pump();

    final slider = tester.getRect(find.byType(Slider));
    final filmstrip = tester.getRect(
      find.bySemanticsLabel('Attachment 1 of 2'),
    );
    expect(slider.bottom, lessThanOrEqualTo(filmstrip.top));
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(
      tester.getRect(find.byTooltip('Pause')).bottom,
      lessThanOrEqualTo(filmstrip.top),
    );

    final drag = await tester.startGesture(slider.center);
    await drag.moveBy(const Offset(80, 0));
    await tester.pump();
    await drag.up();
    await tester.pump();
    final seeks = players.single.calls
        .where((call) => call.startsWith('seek'))
        .toList();
    expect(seeks, hasLength(1));
    expect(int.parse(seeks.single.split(' ').last), greaterThan(50));

    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Mute'), findsOneWidget);
    expect(find.text('01:40'), findsOneWidget);
    expect(find.textContaining(':'), findsWidgets);

    await tester.tapAt(tester.getCenter(find.byType(OrbixaVideoPlayer)));
    await tester.pump();
    expect(find.byType(Slider), findsNothing);
    expect(find.bySemanticsLabel('Attachment 1 of 2'), findsNothing);

    await tester.tapAt(tester.getCenter(find.byType(OrbixaVideoPlayer)));
    await tester.pump();
    await tester.pump();
    expect(find.byType(Slider), findsOneWidget);
    expect(find.bySemanticsLabel('Attachment 1 of 2'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });

  testWidgets(
    'iPhone and iPad keep seek, play, and mute hittable above the filmstrip',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      Future<void> check(
        Size size,
        FakeViewPadding padding, {
        TargetPlatform platform = TargetPlatform.android,
      }) async {
        debugDefaultTargetPlatformOverride = platform;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.view.padding = padding;

        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            videoPlaybackFactoryProvider.overrideWithValue(({
              required hardwareDecode,
            }) {
              final player = createPlayer();
              players.add(player);
              return (player: player, picture: const SizedBox.expand());
            }),
          ],
        );
        addTearDown(container.dispose);

        const video = Attachment(
          attachmentId: 'scene',
          postId: '1',
          sourceId: 'test',
          boardId: 'g',
          threadId: '1',
          filename: 'scene',
          extension: 'webm',
          mimeType: 'video/webm',
          mediaUrl: 'file:///tmp/scene.webm',
          mediaKind: MediaKind.video,
        );
        const still = Attachment(
          attachmentId: 'still',
          postId: '2',
          sourceId: 'test',
          boardId: 'g',
          threadId: '1',
          filename: 'still',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'file:///tmp/still.png',
          mediaKind: MediaKind.image,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: MediaViewerScreen(attachments: [video, still]),
            ),
          ),
        );
        await settle(tester);
        await tester.pump();
        players.last.durations.add(const Duration(seconds: 100));
        players.last.at(const Duration(seconds: 10));
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));

        final slider = tester.getRect(find.byType(Slider));
        final filmstrip = tester.getRect(
          find.bySemanticsLabel('Attachment 1 of 2'),
        );
        final pause = tester.getRect(find.byTooltip('Pause'));
        final mute = tester.getRect(find.byTooltip('Mute'));
        expect(slider.bottom, lessThanOrEqualTo(filmstrip.top));
        expect(pause.bottom, lessThanOrEqualTo(filmstrip.top));
        expect(mute.bottom, lessThanOrEqualTo(filmstrip.top));
        expect(
          tester
              .hitTestOnBinding(slider.center)
              .path
              .map((entry) => entry.target.runtimeType.toString()),
          contains('_RenderSlider'),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await settle(tester);
        debugDefaultTargetPlatformOverride = null;
      }

      await check(
        const Size(390, 844),
        const FakeViewPadding(top: 47, bottom: 34),
        platform: TargetPlatform.iOS,
      );
      await check(
        const Size(768, 1024),
        const FakeViewPadding(top: 24, bottom: 20),
        platform: TargetPlatform.iOS,
      );
    },
  );

  testWidgets('a vertical swipe on a video opens the next video', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        videoPlaybackFactoryProvider.overrideWithValue(({
          required hardwareDecode,
        }) {
          final player = createPlayer();
          players.add(player);
          return (player: player, picture: const SizedBox.expand());
        }),
      ],
    );
    addTearDown(container.dispose);

    const first = Attachment(
      attachmentId: 'one',
      postId: '1',
      sourceId: 'test',
      boardId: 'g',
      threadId: '1',
      filename: 'one',
      extension: 'webm',
      mimeType: 'video/webm',
      mediaUrl: 'file:///tmp/one.webm',
      mediaKind: MediaKind.video,
    );
    const second = Attachment(
      attachmentId: 'two',
      postId: '2',
      sourceId: 'test',
      boardId: 'g',
      threadId: '1',
      filename: 'two',
      extension: 'webm',
      mimeType: 'video/webm',
      mediaUrl: 'file:///tmp/two.webm',
      mediaKind: MediaKind.video,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: MediaViewerScreen(attachments: [first, second]),
        ),
      ),
    );
    await settle(tester);
    expect(find.bySemanticsLabel('Attachment 1 of 2'), findsOneWidget);

    await tester.fling(
      find.byType(MediaViewerScreen),
      const Offset(0, -280),
      1000,
    );
    await settle(tester);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Attachment 2 of 2' &&
            widget.properties.selected == true,
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });
}
