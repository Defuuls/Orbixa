import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app/app_router.dart';
import 'app/providers.dart';
import 'features/onboarding/onboarding_controller.dart';
import 'app/theme.dart';
import 'core/networking/encrypted_dns.dart';
import 'platform/device_performance.dart';
import 'platform/platform_bridge.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DevicePerformance.applyImageCache();
  MediaKit.ensureInitialized();

  final supportDir = await getApplicationSupportDirectory();
  final tempDir = await getTemporaryDirectory();
  final dbPath = p.join(supportDir.path, 'orbixa.sqlite');
  final downloadsDir = p.join(supportDir.path, 'downloads');
  final cacheDir = p.join(tempDir.path, 'orbixa_cache');
  await Directory(downloadsDir).create(recursive: true);
  await Directory(cacheDir).create(recursive: true);

  final db = OrbixaDatabase.openFile(dbPath);
  final prefs = await SharedPreferences.getInstance();
  EncryptedDnsResolver.shared.configure(
    enabled: prefs.getBool('orbixa_encrypted_dns_enabled') ?? true,
    provider:
        EncryptedDnsProvider.tryParse(
          prefs.getString('orbixa_encrypted_dns_provider'),
        ) ??
        EncryptedDnsProvider.cloudflare,
    fallbackToSystem: prefs.getBool('orbixa_encrypted_dns_fallback') ?? true,
  );
  final retentionDays = prefs.getInt(kCacheRetentionDaysPrefKey) ?? 30;
  if (retentionDays > 0) {
    db.pruneOldCachedData(retention: Duration(days: retentionDays));
  }
  final appVersion =
      await const PlatformBridge().getAppVersion() ?? kDefaultAppVersion;

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        databaseFilePathProvider.overrideWithValue(dbPath),
        downloadsDirectoryProvider.overrideWithValue(downloadsDir),
        cacheDirectoryProvider.overrideWithValue(cacheDir),
        sharedPreferencesProvider.overrideWithValue(prefs),
        appVersionProvider.overrideWithValue(appVersion),
      ],
      child: const OrbixaApp(),
    ),
  );
}

class OrbixaApp extends ConsumerStatefulWidget {
  const OrbixaApp({super.key, this.initialLocation});

  /// Where to start. Null continues at the board or thread opened last.
  final String? initialLocation;

  @override
  ConsumerState<OrbixaApp> createState() => _OrbixaAppState();
}

class _OrbixaAppState extends ConsumerState<OrbixaApp> {
  late final GoRouter _router = createOrbixaRouter(
    initialLocation:
        widget.initialLocation ??
        locationOf(
          board: ref.read(selectedBoardProvider),
          thread: ref.read(selectedThreadSummaryProvider),
        ),
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final theme = OrbixaTheme.forHost(OrbixaTheme.forMode(themeMode));
    return MaterialApp.router(
      title: 'Orbixa',
      debugShowCheckedModeBanner: false,
      theme: theme,
      scrollBehavior: const OrbixaScrollBehavior(),
      routerConfig: _router,
      builder: (context, child) {
        final highContrast = MediaQuery.highContrastOf(context);
        final resolved = highContrast
            ? OrbixaTheme.forHost(
                OrbixaTheme.forMode(themeMode, increasedContrast: true),
              )
            : theme;
        return Theme(data: resolved, child: child ?? const SizedBox.shrink());
      },
    );
  }
}
