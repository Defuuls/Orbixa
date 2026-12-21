/// Pure helpers for reading Keep a Changelog sections shipped with the app.
///
/// Used by the in-app What's New UI. Release tooling keeps its own copy in
/// `tool/release_changelog.dart` so CLI scripts stay free of Flutter imports.
library;

/// Strips the build metadata (`+NNNN`) from an app version string.
String displayAppVersion(String rawVersion) => rawVersion.split('+').first;

/// Maps `20.5.0+2005` / `20.5.0` / `20.5` to the Keep a Changelog key `20.5`.
String changelogVersionKey(String rawVersion) {
  final display = displayAppVersion(rawVersion);
  final parts = display.split('.');
  if (parts.length >= 2) {
    return '${parts[0]}.${parts[1]}';
  }
  return display;
}

/// Extracts the body under `## [<heading>]` (version or `Unreleased`).
///
/// Returns `null` when the heading is missing. Empty bodies return `''`.
String? extractChangelogSection(String changelogContent, String heading) {
  final lines = changelogContent.replaceAll('\r\n', '\n').split('\n');
  final headerPattern = RegExp(
    '^##\\s+\\[${RegExp.escape(heading)}\\](?:\\s|\$)',
  );
  int? startIndex;
  for (var i = 0; i < lines.length; i++) {
    if (headerPattern.hasMatch(lines[i].trim())) {
      startIndex = i + 1;
      break;
    }
  }
  if (startIndex == null) return null;

  final bodyLines = <String>[];
  for (var i = startIndex; i < lines.length; i++) {
    if (lines[i].trim().startsWith('## [')) break;
    bodyLines.add(lines[i]);
  }
  return bodyLines.join('\n').trim();
}

/// Softens markdown changelog bodies into readable plain text for sheets.
String formatChangelogForDisplay(String markdownBody) {
  return markdownBody
      .replaceAll('\r\n', '\n')
      .replaceAllMapped(
        RegExp(r'^###\s+(.+)$', multiLine: true),
        (m) => '${m[1]}:',
      )
      .replaceAll('**', '')
      .replaceAll('`', '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
      .trim();
}

/// Notes shown by the What's New CTA: installed version section, with
/// Unreleased appended when that section has content.
class WhatsNewNotes {
  const WhatsNewNotes({required this.title, required this.body});

  final String title;
  final String body;
}

/// Resolves in-app What's New copy from [changelogContent] for [appVersion].
WhatsNewNotes resolveWhatsNewNotes(String changelogContent, String appVersion) {
  final key = changelogVersionKey(appVersion);
  final versionBody = extractChangelogSection(changelogContent, key);
  final unreleasedBody = extractChangelogSection(
    changelogContent,
    'Unreleased',
  );

  final parts = <String>[];
  if (versionBody != null && versionBody.isNotEmpty) {
    parts.add(formatChangelogForDisplay(versionBody));
  }
  if (unreleasedBody != null && unreleasedBody.isNotEmpty) {
    final label = parts.isEmpty ? null : 'Unreleased';
    final formatted = formatChangelogForDisplay(unreleasedBody);
    parts.add(label == null ? formatted : '$label\n\n$formatted');
  }

  if (parts.isEmpty) {
    return WhatsNewNotes(
      title: "What's New in Orbixa $key",
      body: 'No release notes are bundled for this build yet.',
    );
  }

  return WhatsNewNotes(
    title: "What's New in Orbixa $key",
    body: parts.join('\n\n'),
  );
}
