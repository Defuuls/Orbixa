import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/changelog_notes.dart';

void main() {
  test('maps app versions to Keep a Changelog keys', () {
    expect(changelogVersionKey('20.5.0+2005'), '20.5');
    expect(changelogVersionKey('20.5.0'), '20.5');
    expect(changelogVersionKey('17.1.0+1701'), '17.1');
    expect(displayAppVersion('20.5.0+2005'), '20.5.0');
  });

  test('extracts Unreleased and version sections', () {
    const sample = '''
# Changelog

## [Unreleased]

### Added
- Upcoming note.

## [20.5] — Prismatic Pearl

### Fixed
- **Vault** import.

## [20.4] — Prismatic Pearl

### Added
- Older note.
''';

    expect(
      extractChangelogSection(sample, 'Unreleased'),
      contains('Upcoming note'),
    );
    expect(extractChangelogSection(sample, '20.5'), contains('Vault'));
    expect(extractChangelogSection(sample, '19.0'), isNull);
  });

  test('resolveWhatsNewNotes prefers version and appends Unreleased', () {
    const sample = '''
## [Unreleased]

### Added
- **DoH** support.

## [20.5] — Pearl

### Fixed
- **Vault** import.
''';

    final notes = resolveWhatsNewNotes(sample, '20.5.0+2005');
    expect(notes.title, "What's New in Orbixa 20.5");
    expect(notes.body, contains('Vault'));
    expect(notes.body, contains('Unreleased'));
    expect(notes.body, contains('DoH'));
    expect(notes.body, isNot(contains('**')));
  });

  test('resolveWhatsNewNotes falls back to Unreleased alone', () {
    const sample = '''
## [Unreleased]

### Added
- Only unreleased.
''';
    final notes = resolveWhatsNewNotes(sample, '99.0.0+9900');
    expect(notes.title, "What's New in Orbixa 99.0");
    expect(notes.body, contains('Only unreleased'));
    expect(notes.body, isNot(contains('Unreleased\n\n')));
  });

  test('bundled CHANGELOG.md has Unreleased and 20.5 sections', () {
    final content = File('CHANGELOG.md').readAsStringSync();
    final unreleased = extractChangelogSection(content, 'Unreleased');
    final v205 = extractChangelogSection(content, '20.5');
    expect(unreleased, isNotNull);
    expect(unreleased, contains("What's New notes"));
    expect(unreleased, contains('Slim first-run browser page'));
    expect(v205, isNotNull);
    expect(v205, contains('Vault import key isolation'));

    final notes = resolveWhatsNewNotes(content, '20.5.0+2005');
    expect(notes.body, contains('Vault import key isolation'));
    expect(notes.body, contains("What's New notes"));
  });
}
