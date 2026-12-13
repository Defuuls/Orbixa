import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'app/orbixa_shell.dart';
import 'app/providers.dart';
import 'app/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final supportDir = await getApplicationSupportDirectory();
  final tempDir = await getTemporaryDirectory();
  final dbPath = p.join(supportDir.path, 'orbixa.sqlite');
  final downloadsDir = p.join(supportDir.path, 'downloads');
  final cacheDir = p.join(tempDir.path, 'orbixa_cache');
  await Directory(downloadsDir).create(recursive: true);
  await Directory(cacheDir).create(recursive: true);

  final db = OrbixaDatabase.openFile(dbPath);

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        downloadsDirectoryProvider.overrideWithValue(downloadsDir),
        cacheDirectoryProvider.overrideWithValue(cacheDir),
      ],
      child: const OrbixaApp(),
    ),
  );
}

final GoRouter _router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (context, state) => const OrbixaShell()),
  ],
);

class OrbixaApp extends StatelessWidget {
  const OrbixaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Orbixa',
      debugShowCheckedModeBanner: false,
      theme: OrbixaTheme.dark(),
      routerConfig: _router,
    );
  }
}
