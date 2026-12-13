import 'dart:io';

/// Curated unique color shades for Orbixa major releases (1.0, 2.0, 3.0, ...).
class ReleaseShade {
  const ReleaseShade({
    required this.major,
    required this.name,
    required this.hex,
  });

  final int major;
  final String name;
  final String hex;

  String get version => '$major.0';
  String get buildName => '$major.0.0';
  String get slug => name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  String get releaseTitle => 'Orbixa $version — $name';
  String get apkFilename => 'orbixa-$version-$slug.apk';
}

const List<ReleaseShade> kReleaseShades = [
  ReleaseShade(major: 1, name: 'Obsidian Plum', hex: '#1A102B'),
  ReleaseShade(major: 2, name: 'Celestial Amber', hex: '#F2C57C'),
  ReleaseShade(major: 3, name: 'Nebula Indigo', hex: '#3B2D7A'),
  ReleaseShade(major: 4, name: 'Crimson Nebula', hex: '#9E2A4B'),
  ReleaseShade(major: 5, name: 'Astral Viridian', hex: '#1E6B5C'),
  ReleaseShade(major: 6, name: 'Solaris Ochre', hex: '#C88A2E'),
  ReleaseShade(major: 7, name: 'Abyssal Cerulean', hex: '#164B73'),
  ReleaseShade(major: 8, name: 'Amethyst Dusk', hex: '#5C3478'),
  ReleaseShade(major: 9, name: 'Gilded Umber', hex: '#7A542E'),
  ReleaseShade(major: 10, name: 'Starlight Silver', hex: '#C9CED6'),
  ReleaseShade(major: 11, name: 'Cobalt Eclipse', hex: '#223B7A'),
  ReleaseShade(major: 12, name: 'Velvet Carmine', hex: '#7E1E3A'),
  ReleaseShade(major: 13, name: 'jade Horizon', hex: '#287A62'),
  ReleaseShade(major: 14, name: 'Burnished Copper', hex: '#B5633A'),
  ReleaseShade(major: 15, name: 'Twilight Slate', hex: '#3F4A5C'),
  ReleaseShade(major: 16, name: 'Orchid Dusk', hex: '#8A4E7D'),
  ReleaseShade(major: 17, name: 'Midnight Teal', hex: '#134F5C'),
  ReleaseShade(major: 18, name: 'Saffron Glow', hex: '#E0A43B'),
  ReleaseShade(major: 19, name: 'Garnet Shadow', hex: '#631D2D'),
  ReleaseShade(major: 20, name: 'Prismatic Pearl', hex: '#E6E2DC'),
];

/// Parses a tag or version input like `v1.0`, `1.0`, `v2.0`, `3.0` into a [ReleaseShade].
ReleaseShade resolveReleaseShade(String rawVersion) {
  final cleaned = rawVersion.trim().replaceFirst(
    RegExp(r'^v', caseSensitive: false),
    '',
  );
  final match = RegExp(r'^(\d+)\.0(?:\.0)?$').firstMatch(cleaned);
  if (match == null) {
    throw FormatException(
      'Invalid release version "$rawVersion". Expected format: 1.0, 2.0, 3.0, etc.',
    );
  }
  final major = int.parse(match.group(1)!);
  if (major < 1) {
    throw FormatException('Major version must be >= 1 (got $major).');
  }
  if (major <= kReleaseShades.length) {
    final shade = kReleaseShades[major - 1];
    // Ensure title casing
    return ReleaseShade(
      major: shade.major,
      name: _titleCase(shade.name),
      hex: shade.hex,
    );
  }
  const extraPrefixes = [
    'Astral',
    'Obsidian',
    'Celestial',
    'Nebula',
    'Solaris',
    'Abyssal',
  ];
  const extraHues = [
    'Sapphire',
    'Vermilion',
    'Malachite',
    'Topaz',
    'Onyx',
    'Tourmaline',
    'Peridot',
  ];
  final idx = major - kReleaseShades.length - 1;
  final name =
      '${extraPrefixes[idx % extraPrefixes.length]} ${extraHues[(idx ~/ extraPrefixes.length) % extraHues.length]} #$major';
  return ReleaseShade(major: major, name: name, hex: '#4B3A6B');
}

String _titleCase(String input) {
  return input
      .split(' ')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('Usage: dart run tool/release_metadata.dart <version|tag>');
    exit(2);
  }
  final shade = resolveReleaseShade(args.first);
  stdout.writeln('VERSION=${shade.version}');
  stdout.writeln('BUILD_NAME=${shade.buildName}');
  stdout.writeln('BUILD_NUMBER=${shade.major}');
  stdout.writeln('CODENAME=${shade.name}');
  stdout.writeln('HEX=${shade.hex}');
  stdout.writeln('SLUG=${shade.slug}');
  stdout.writeln('TITLE=${shade.releaseTitle}');
  stdout.writeln('APK_FILENAME=${shade.apkFilename}');
}
