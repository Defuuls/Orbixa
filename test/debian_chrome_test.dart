import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/app_router.dart';
import 'package:orbixa/app/orbixa_shell.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/features/media/orbixa_video_player.dart';

void main() {
  testWidgets('Debian uses the same floating tab bar as iPhone', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: OrbixaTabBar(
            selected: AppTab.home,
            onSelected: (_) {},
          ),
        ),
      ),
    );

    expect(
      OrbixaChrome.floats(tester.element(find.byType(OrbixaTabBar))),
      isTrue,
    );
    expect(
      tester.widget<OrbixaChrome>(find.byType(OrbixaChrome)).radius,
      BorderRadius.circular(28),
    );
  });

  testWidgets('iPhone uses the floating tab bar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: OrbixaTabBar(
            selected: AppTab.home,
            onSelected: (_) {},
          ),
        ),
      ),
    );

    expect(
      OrbixaChrome.floats(tester.element(find.byType(OrbixaTabBar))),
      isTrue,
    );
  });

  testWidgets('Android uses the floating tab bar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: OrbixaTabBar(
            selected: AppTab.home,
            onSelected: (_) {},
          ),
        ),
      ),
    );

    expect(
      OrbixaChrome.floats(tester.element(find.byType(OrbixaTabBar))),
      isTrue,
    );
    expect(
      tester.widget<OrbixaChrome>(find.byType(OrbixaChrome)).radius,
      BorderRadius.circular(28),
    );
  });

  test('Every platform adopts the iPhone theme platform', () {
    final linuxTheme = ThemeData(platform: TargetPlatform.linux);
    final hosted = OrbixaTheme.forHost(linuxTheme, host: TargetPlatform.linux);
    expect(hosted.platform, TargetPlatform.iOS);

    final androidTheme = ThemeData(platform: TargetPlatform.android);
    expect(
      OrbixaTheme.forHost(androidTheme, host: TargetPlatform.android).platform,
      TargetPlatform.iOS,
    );
    expect(
      OrbixaTheme.forHost(
        ThemeData(platform: TargetPlatform.iOS),
        host: TargetPlatform.iOS,
      ).platform,
      TargetPlatform.iOS,
    );
  });

  test('Debian video decode uses the GPU and can fall back', () {
    expect(videoHardwareDecoder(linux: true, enabled: true), 'auto-safe');
    expect(videoHardwareDecoder(linux: true, enabled: false), 'no');
    expect(videoHardwareDecoder(linux: false, enabled: true), isNull);
  });
}
