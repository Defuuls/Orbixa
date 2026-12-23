import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app/orbixa_shell.dart';
import 'app/providers.dart';
import 'app/theme.dart';
import 'core/networking/encrypted_dns.dart';
import 'features/media/media_route.dart';
import 'features/onboarding/onboarding_controller.dart';
import 'features/onboarding/onboarding_screen.dart';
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

/// Builds the in-app router. Media is pushed as its own page so the browse
/// shell, catalog, and thread stay mounted underneath.
GoRouter createOrbixaRouter({String initialLocation = '/'}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(path: '/', builder: (context, state) => const OrbixaRootGate()),
      GoRoute(
        path: '/board/:sourceId/:boardId',
        builder: (context, state) => OrbixaRootGate(
          initialSourceId: state.pathParameters['sourceId'],
          initialBoardId: state.pathParameters['boardId'],
        ),
      ),
      GoRoute(
        path: '/thread/:sourceId/:boardId/:threadId',
        builder: (context, state) => OrbixaRootGate(
          initialSourceId: state.pathParameters['sourceId'],
          initialBoardId: state.pathParameters['boardId'],
          initialThreadId: state.pathParameters['threadId'],
        ),
      ),
      GoRoute(
        path: '/thread/:sourceId/:boardId/:threadId/media/:attachmentId',
        builder: (context, state) => MediaRouteScreen(
          sourceId: state.pathParameters['sourceId'] ?? '',
          boardId: state.pathParameters['boardId'] ?? '',
          threadId: state.pathParameters['threadId'] ?? '',
          attachmentId: state.pathParameters['attachmentId'] ?? '',
        ),
      ),
    ],
  );
}

/// Displays [OnboardingScreen] on first launch and [OrbixaShell] once completed.
class OrbixaRootGate extends ConsumerStatefulWidget {
  const OrbixaRootGate({
    super.key,
    this.initialSourceId,
    this.initialBoardId,
    this.initialThreadId,
  });

  final String? initialSourceId;
  final String? initialBoardId;
  final String? initialThreadId;

  @override
  ConsumerState<OrbixaRootGate> createState() => _OrbixaRootGateState();
}

class _OrbixaRootGateState extends ConsumerState<OrbixaRootGate> {
  bool _appliedInitialRoute = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialSourceId != null ||
        widget.initialBoardId != null ||
        widget.initialThreadId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyDeepLink());
    }
  }

  void _applyDeepLink() {
    if (!mounted || _appliedInitialRoute) return;
    _appliedInitialRoute = true;
    final sourceId = widget.initialSourceId;
    final boardId = widget.initialBoardId;
    final threadId = widget.initialThreadId;
    if (sourceId == null || boardId == null) return;

    final sources = ref.read(sourcesProvider);
    final source = sources.where((s) => s.id == sourceId).firstOrNull;
    if (source != null) {
      ref.read(selectedSourceProvider.notifier).state = source;
    }
    ref.read(selectedBoardProvider.notifier).state = Board(
      sourceId: sourceId,
      boardId: boardId,
      title: boardId,
    );
    if (threadId != null) {
      ref.read(selectedThreadSummaryProvider.notifier).state = Thread(
        sourceId: sourceId,
        boardId: boardId,
        threadId: threadId,
        opPost: Post(
          sourceId: sourceId,
          boardId: boardId,
          threadId: threadId,
          postId: threadId,
          timestamp: DateTime.now(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final completed = ref.watch(onboardingCompletedProvider);
    if (!completed) {
      return OnboardingScreen(
        onCompleted: () =>
            ref.read(onboardingCompletedProvider.notifier).completeOnboarding(),
      );
    }
    return const OrbixaShell();
  }
}

class OrbixaApp extends ConsumerStatefulWidget {
  const OrbixaApp({super.key, this.initialLocation = '/'});

  final String initialLocation;

  @override
  ConsumerState<OrbixaApp> createState() => _OrbixaAppState();
}

class _OrbixaAppState extends ConsumerState<OrbixaApp> {
  late final GoRouter _router = createOrbixaRouter(
    initialLocation: widget.initialLocation,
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
