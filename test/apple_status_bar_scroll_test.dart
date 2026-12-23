import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/widgets/apple_status_bar_scroll.dart';

Future<void> _tapStatusBar(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  return messenger.handlePlatformMessage(
    'flutter/status_bar',
    const JSONMethodCodec().encodeMethodCall(
      const MethodCall('handleScrollToTop'),
    ),
    (_) {},
  );
}

Future<void> _pumpList(
  WidgetTester tester, {
  required TargetPlatform platform,
  required ScrollController controller,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: platform),
      home: Scaffold(
        body: AppleStatusBarScroll(
          controller: controller,
          child: ListView.builder(
            controller: controller,
            itemCount: 80,
            itemBuilder: (_, index) =>
                SizedBox(height: 40, child: Text('$index')),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('iOS status bar tap scrolls the list to the top', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await _pumpList(
      tester,
      platform: TargetPlatform.iOS,
      controller: controller,
    );
    controller.jumpTo(400);
    await tester.pump();
    expect(controller.offset, 400);

    await _tapStatusBar(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));

    expect(controller.offset, 0);
  });

  testWidgets('a list inside a tab stays put under a dialog', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => Material(
              child: AppleStatusBarScroll(
                controller: controller,
                child: ListView(
                  controller: controller,
                  children: const [SizedBox(height: 4000)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(400);
    await tester.pump();

    showDialog<void>(
      context: tester.element(find.byType(ListView)),
      builder: (_) => const SizedBox(),
    ).ignore();
    await tester.pump(const Duration(seconds: 1));
    await _tapStatusBar(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    expect(controller.offset, 400);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await _tapStatusBar(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    expect(controller.offset, 0);
  });

  testWidgets('Android ignores the status bar scroll-to-top call', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await _pumpList(
      tester,
      platform: TargetPlatform.android,
      controller: controller,
    );
    controller.jumpTo(400);
    await tester.pump();

    await _tapStatusBar(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));

    expect(controller.offset, 400);
  });

  testWidgets('a hidden iOS list does not scroll', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: TickerMode(
            enabled: false,
            child: AppleStatusBarScroll(
              controller: controller,
              child: ListView.builder(
                controller: controller,
                itemCount: 80,
                itemBuilder: (_, index) =>
                    SizedBox(height: 40, child: Text('$index')),
              ),
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(400);
    await tester.pump();

    await _tapStatusBar(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));

    expect(controller.offset, 400);
  });
}
