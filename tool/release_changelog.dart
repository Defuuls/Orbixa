import 'dart:io';
import 'release_metadata.dart';

/// Extracts the changelog section for [version] from [changelogContent].
///
/// Throws a [FormatException] if `## [<version>]` is missing or empty,
/// ensuring every release includes explicit release notes.
String extractChangelogForVersion(String changelogContent, String rawVersion) {
  final shade = resolveReleaseShade(rawVersion);
  final version = shade.version;
  final lines = changelogContent.replaceAll('\r\n', '\n').split('\n');

  final headerPattern = RegExp(
    '^##\\s+\\[${RegExp.escape(version)}\\](?:\\s|\\\$)',
  );
  int? startIndex;
  for (var i = 0; i < lines.length; i++) {
    if (headerPattern.hasMatch(lines[i].trim())) {
      startIndex = i + 1;
      break;
    }
  }
  if (startIndex == null) {
    throw FormatException(
      'CHANGELOG.md is missing a "## [$version]" section. '
      'Every release must document its changes in CHANGELOG.md.',
    );
  }

  final bodyLines = <String>[];
  for (var i = startIndex; i < lines.length; i++) {
    if (lines[i].trim().startsWith('## [')) break;
    bodyLines.add(lines[i]);
  }

  final body = bodyLines.join('\n').trim();
  if (body.isEmpty) {
    throw FormatException(
      'CHANGELOG.md section "## [$version]" is empty. '
      'Add release notes before tagging or dispatching a release.',
    );
  }
  return body;
}

/// Converts markdown changelog notes into plain text suitable for TestFlight's
/// "What to Test" field (4000-character App Store Connect limit).
String formatForTestFlight(String markdownBody, {int maxChars = 3900}) {
  final cleaned = markdownBody
      .replaceAll('\r\n', '\n')
      .replaceAllMapped(
        RegExp(r'^###\s+(.+)$', multiLine: true),
        (m) => '${m[1]}:',
      )
      .replaceAll('**', '')
      .replaceAll('`', '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
      .trim();

  if (cleaned.length <= maxChars) return cleaned;
  return '${cleaned.substring(0, maxChars - 3).trimRight()}...';
}

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln(
      'Usage: dart run tool/release_changelog.dart <version> [changelog_path] [github_notes_out] [testflight_notes_out]',
    );
    exit(2);
  }

  final rawVersion = args[0];
  final changelogPath = args.length > 1 ? args[1] : 'CHANGELOG.md';
  final githubOutPath = args.length > 2 ? args[2] : null;
  final testflightOutPath = args.length > 3 ? args[3] : null;

  final content = File(changelogPath).readAsStringSync();
  final body = extractChangelogForVersion(content, rawVersion);
  final testflightNotes = formatForTestFlight(body);

  if (githubOutPath != null) {
    File(githubOutPath).writeAsStringSync('$body\n');
  }
  if (testflightOutPath != null) {
    File(testflightOutPath).writeAsStringSync('$testflightNotes\n');
  }
  if (githubOutPath == null && testflightOutPath == null) {
    stdout.writeln(body);
  }
}
