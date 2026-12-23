import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';

import '../tool/release_changelog.dart';
import '../tool/release_metadata.dart';

void main() {
  test('resolves 1.0, 2.0, 3.0 versions to unique color shades', () {
    final v1 = resolveReleaseShade('1.0');
    final v2 = resolveReleaseShade('v2.0');
    final v3 = resolveReleaseShade('3.0');

    expect(v1.version, '1.0');
    expect(v1.name, 'Obsidian Plum');
    expect(v1.releaseTitle, 'Orbixa 1.0 — Obsidian Plum');
    expect(v1.apkFilename, 'orbixa-1.0-obsidian-plum.apk');
    expect(v1.debFilename, 'orbixa-1.0-obsidian-plum.deb');

    expect(v2.version, '2.0');
    expect(v2.name, 'Celestial Amber');
    expect(v2.buildName, '2.0.0');
    expect(v2.major, 2);

    expect(v3.version, '3.0');
    expect(v3.name, 'Nebula Indigo');

    expect(v2.buildNumber, 200);
    expect(v2.releaseTitle, 'Orbixa 2.0 — Celestial Amber');
    expect(v2.apkFilename, 'orbixa-2.0-celestial-amber.apk');

    // Bare-major and full-semver spellings resolve to the same release.
    expect(resolveReleaseShade('2').version, '2.0');
    expect(resolveReleaseShade('v2.0.0').version, '2.0');
  });

  test('supports point releases while preserving major color shade', () {
    final p1 = resolveReleaseShade('17.1');
    expect(p1.major, 17);
    expect(p1.minor, 1);
    expect(p1.version, '17.1');
    expect(p1.buildName, '17.1.0');
    expect(p1.buildNumber, 1701);
    expect(p1.name, resolveReleaseShade('17.0').name);
    expect(p1.apkFilename, 'orbixa-17.1-midnight-teal.apk');

    final p2 = resolveReleaseShade('v2.12');
    expect(p2.version, '2.12');
    expect(p2.buildNumber, 212);
    expect(p2.name, 'Celestial Amber');

    expect(() => resolveReleaseShade('2.100'), throwsFormatException);
  });

  test('all 99 curated color shade names and hex codes are unique', () {
    expect(kReleaseShades, hasLength(99));
    final names = kReleaseShades.map((s) => s.name.toLowerCase()).toSet();
    final hexes = kReleaseShades.map((s) => s.hex.toUpperCase()).toSet();
    expect(names, hasLength(99));
    expect(hexes, hasLength(99));

    final v99 = resolveReleaseShade('99.0');
    expect(v99.version, '99.0');
    expect(v99.name, 'Astral Crown Gold');
    expect(v99.apkFilename, 'orbixa-99.0-astral-crown-gold.apk');
  });

  test('rejects invalid release version formats', () {
    expect(() => resolveReleaseShade('1.2.3'), throwsFormatException);
    expect(() => resolveReleaseShade('0.0'), throwsFormatException);
  });

  test('extracts CHANGELOG section and rejects missing or empty entries', () {
    const sample = '''
# Changelog

## [4.0] — Crimson Nebula (`#9E2A4B`) - 2026-12-12

### Added
- Cross-platform WebM playback via `media_kit`.

## [3.0] — Nebula Indigo (`#3B2D7A`) - 2026-12-12

### Added
- Built-in directory entries.

## [5.0] — Empty

''';

    final body = extractChangelogForVersion(sample, 'v4.0');
    expect(body, contains('Cross-platform WebM playback'));

    final tf = formatForTestFlight(body);
    expect(tf, contains('Added:'));
    expect(tf, isNot(contains('`')));

    expect(
      () => extractChangelogForVersion(sample, '6.0'),
      throwsFormatException,
    );
    expect(
      () => extractChangelogForVersion(sample, '5.0'),
      throwsFormatException,
    );
  });

  test('pubspec, the in-app default, and CHANGELOG agree on 21.0', () {
    const shade = '21.0';
    final release = resolveReleaseShade(shade);
    final expected = '${release.buildName}+${release.buildNumber}';
    expect(expected, '21.0.0+2100');
    expect(release.name, 'Sapphire Nocturne');
    expect(kDefaultAppVersion, expected);

    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      RegExp(
        r'^version:\s*(\S+)',
        multiLine: true,
      ).firstMatch(pubspec)?.group(1),
      expected,
    );

    final notes = extractChangelogForVersion(
      File('CHANGELOG.md').readAsStringSync(),
      shade,
    );
    expect(notes, contains('Home, Search, Saved and Media tabs'));
    expect(notes, contains('New post row'));
  });
}
