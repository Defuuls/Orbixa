import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/ipad/thumb_dock.dart';
import 'package:orbixa/features/pencil/pencil_host.dart';
import 'package:orbixa/platform/pencil_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the thumb dock keeps actions on the holding side', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: IpadThumbDock(
              onSearch: () {},
              onRefresh: () {},
              onBookmark: () {},
            ),
          ),
        ),
      ),
    );

    final rightSearch = tester.getCenter(find.byTooltip('Search'));
    expect(rightSearch.dx, greaterThan(400));

    container.read(tabletHoldingHandProvider.notifier).state = 'left';
    await tester.pump();
    final leftSearch = tester.getCenter(find.byTooltip('Search'));
    expect(leftSearch.dx, lessThan(200));
  });

  testWidgets('a Pencil squeeze opens the palette and a tap toggles media', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final events = StreamController<PencilEvent>.broadcast();
    PencilBridge.debugEvents = events.stream;
    addTearDown(() async {
      PencilBridge.debugEvents = null;
      await events.close();
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    var bookmarks = 0;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: PencilHost(
            onBookmark: () => bookmarks++,
            onRefresh: () {},
            onOpenSearch: () {},
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      ),
    );
    await tester.pump();

    events.add(
      const PencilEvent(
        type: 'squeeze',
        phase: 'ended',
        preferred: 'showContextualPalette',
        position: Offset(120, 180),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('Bookmark'), findsOneWidget);
    expect(find.byTooltip('Media only'), findsOneWidget);

    await tester.tap(find.byTooltip('Bookmark'));
    await tester.pump();
    expect(bookmarks, 1);
    expect(find.byTooltip('Close Pencil palette'), findsNothing);

    events.add(
      const PencilEvent(
        type: 'tap',
        preferred: 'switchEraser',
        position: Offset(40, 40),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(container.read(threadCommandProvider), 'mediaOnly');
    expect(container.read(threadCommandTickProvider), 1);
  });

  testWidgets('Pencil hover shows the thread under the tip', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final events = StreamController<PencilEvent>.broadcast();
    PencilBridge.debugEvents = events.stream;
    addTearDown(() async {
      PencilBridge.debugEvents = null;
      await events.close();
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(pencilHoverThreadProvider.notifier).state =
        'Local Models General';

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: PencilHost(
            onBookmark: () {},
            onRefresh: () {},
            onOpenSearch: () {},
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      ),
    );
    await tester.pump();

    events.add(
      const PencilEvent(
        type: 'hover',
        position: Offset(80, 90),
        roll: 0.2,
        altitude: 1.1,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Local Models General'), findsOneWidget);
    expect(find.textContaining('Roll'), findsOneWidget);
  });
}
