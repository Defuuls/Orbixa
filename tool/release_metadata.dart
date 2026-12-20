import 'dart:io';

/// Curated unique color shades for Orbixa releases (1.0 through 99.x).
///
/// Each major release (`1.0`, `2.0`, ...) gets a unique color shade codename;
/// point releases (`17.1`, `17.2`, ..., up to `.99`) inherit their major's
/// color shade and increment the monotonic build number (`major * 100 + minor`).
class ReleaseShade {
  const ReleaseShade({
    required this.major,
    this.minor = 0,
    required this.name,
    required this.hex,
  });

  final int major;
  final int minor;
  final String name;
  final String hex;

  String get version => '$major.$minor';
  String get buildName => '$major.$minor.0';

  /// Monotonic build number on the `major * 100 + minor` scale (supports up to
  /// 99 point releases per major while staying monotonic with legacy `1.01`).
  int get buildNumber => major * 100 + minor;
  String get slug => name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  String get releaseTitle => 'Orbixa $version — $name';
  String get apkFilename => 'orbixa-$version-$slug.apk';
  String get debFilename => 'orbixa-$version-$slug.deb';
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
  ReleaseShade(major: 13, name: 'Jade Horizon', hex: '#287A62'),
  ReleaseShade(major: 14, name: 'Burnished Copper', hex: '#B5633A'),
  ReleaseShade(major: 15, name: 'Twilight Slate', hex: '#3F4A5C'),
  ReleaseShade(major: 16, name: 'Orchid Dusk', hex: '#8A4E7D'),
  ReleaseShade(major: 17, name: 'Midnight Teal', hex: '#134F5C'),
  ReleaseShade(major: 18, name: 'Saffron Glow', hex: '#E0A43B'),
  ReleaseShade(major: 19, name: 'Garnet Shadow', hex: '#631D2D'),
  ReleaseShade(major: 20, name: 'Prismatic Pearl', hex: '#E6E2DC'),
  ReleaseShade(major: 21, name: 'Sapphire Nocturne', hex: '#1C2E5E'),
  ReleaseShade(major: 22, name: 'Rosewood Ember', hex: '#8C3B4A'),
  ReleaseShade(major: 23, name: 'Emerald Canopy', hex: '#1F5E43'),
  ReleaseShade(major: 24, name: 'Bronze Mirage', hex: '#8F6238'),
  ReleaseShade(major: 25, name: 'Glacial Cyan', hex: '#5BA8B8'),
  ReleaseShade(major: 26, name: 'Violet Zenith', hex: '#683F99'),
  ReleaseShade(major: 27, name: 'Terracotta Dawn', hex: '#C45E45'),
  ReleaseShade(major: 28, name: 'Deep Malachite', hex: '#145945'),
  ReleaseShade(major: 29, name: 'Champagne Mist', hex: '#DFCFAF'),
  ReleaseShade(major: 30, name: 'Graphite Void', hex: '#24262E'),
  ReleaseShade(major: 31, name: 'Azure Drift', hex: '#2B6CB0'),
  ReleaseShade(major: 32, name: 'Plum Silhouette', hex: '#4B224D'),
  ReleaseShade(major: 33, name: 'Verdigris Patina', hex: '#438A7B'),
  ReleaseShade(major: 34, name: 'Marigold Flare', hex: '#E69F25'),
  ReleaseShade(major: 35, name: 'Stormy Periwinkle', hex: '#5B6C9E'),
  ReleaseShade(major: 36, name: 'Burgundy Velvet', hex: '#6B1D36'),
  ReleaseShade(major: 37, name: 'Pine Shadow', hex: '#1D4234'),
  ReleaseShade(major: 38, name: 'Topaz Radiance', hex: '#D4943A'),
  ReleaseShade(major: 39, name: 'Pewter Haze', hex: '#7A828E'),
  ReleaseShade(major: 40, name: 'Lavender Frost', hex: '#B49FCC'),
  ReleaseShade(major: 41, name: 'Ultramarine Tide', hex: '#1E3F8C'),
  ReleaseShade(major: 42, name: 'Coral Dusk', hex: '#D66B62'),
  ReleaseShade(major: 43, name: 'Sage Whisper', hex: '#6E8C74'),
  ReleaseShade(major: 44, name: 'Antique Brass', hex: '#9E7F3B'),
  ReleaseShade(major: 45, name: 'Arctic Steel', hex: '#4E6B85'),
  ReleaseShade(major: 46, name: 'Mulberry Ink', hex: '#54234A'),
  ReleaseShade(major: 47, name: 'Lagoon Teal', hex: '#1C7680'),
  ReleaseShade(major: 48, name: 'Honeycomb Gold', hex: '#D9A74A'),
  ReleaseShade(major: 49, name: 'Charcoal Ash', hex: '#34363B'),
  ReleaseShade(major: 50, name: 'Moonstone Glow', hex: '#D4DCE6'),
  ReleaseShade(major: 51, name: 'Royal Lapis', hex: '#234596'),
  ReleaseShade(major: 52, name: 'Cinnabar Spark', hex: '#BD3D33'),
  ReleaseShade(major: 53, name: 'Mossy Cypress', hex: '#385C3E'),
  ReleaseShade(major: 54, name: 'Rustic Sienna', hex: '#964729'),
  ReleaseShade(major: 55, name: 'Skyward Cerulean', hex: '#498FC2'),
  ReleaseShade(major: 56, name: 'Heliotrope Haze', hex: '#7D4E9E'),
  ReleaseShade(major: 57, name: 'Seafoam Jade', hex: '#56A38D'),
  ReleaseShade(major: 58, name: 'Ambergris Sand', hex: '#BA9B6C'),
  ReleaseShade(major: 59, name: 'Ironwood Bark', hex: '#4A372D'),
  ReleaseShade(major: 60, name: 'Opaline Cloud', hex: '#EAE6DF'),
  ReleaseShade(major: 61, name: 'Indigo Trench', hex: '#1D2254'),
  ReleaseShade(major: 62, name: 'Scarlet Horizon', hex: '#B82B3A'),
  ReleaseShade(major: 63, name: 'Olive Grove', hex: '#596935'),
  ReleaseShade(major: 64, name: 'Cinnamon Bark', hex: '#8A482B'),
  ReleaseShade(major: 65, name: 'Aegean Breeze', hex: '#347C99'),
  ReleaseShade(major: 66, name: 'Mauve Twilight', hex: '#7A5470'),
  ReleaseShade(major: 67, name: 'Spruce Canopy', hex: '#1E4F45'),
  ReleaseShade(major: 68, name: 'Sunburst Ochre', hex: '#DE9126'),
  ReleaseShade(major: 69, name: 'Slate Basalt', hex: '#434B54'),
  ReleaseShade(major: 70, name: 'Alabaster Silk', hex: '#EFECE6'),
  ReleaseShade(major: 71, name: 'Prussian Night', hex: '#132A4A'),
  ReleaseShade(major: 72, name: 'Magenta Pulse', hex: '#A62D6C'),
  ReleaseShade(major: 73, name: 'Celadon Mist', hex: '#7DA88B'),
  ReleaseShade(major: 74, name: 'Chestnut Velvet', hex: '#6E3524'),
  ReleaseShade(major: 75, name: 'Beryl Turquoise', hex: '#2D8C8A'),
  ReleaseShade(major: 76, name: 'Wisteria Bloom', hex: '#9470B5'),
  ReleaseShade(major: 77, name: 'Forest Moss', hex: '#2D5935'),
  ReleaseShade(major: 78, name: 'Aurelia Gold', hex: '#E3B84F'),
  ReleaseShade(major: 79, name: 'Obsidian Slate', hex: '#1F232B'),
  ReleaseShade(major: 80, name: 'Quartz Rose', hex: '#CFA1AB'),
  ReleaseShade(major: 81, name: 'Byzantine Purple', hex: '#5E2461'),
  ReleaseShade(major: 82, name: 'Vermilion Flame', hex: '#CC432B'),
  ReleaseShade(major: 83, name: 'Eucalyptus Leaf', hex: '#4C7A65'),
  ReleaseShade(major: 84, name: 'Caramelized Amber', hex: '#AD6B2B'),
  ReleaseShade(major: 85, name: 'Nordic Fjord', hex: '#2D5A73'),
  ReleaseShade(major: 86, name: 'Dusky Iris', hex: '#5D4B8A'),
  ReleaseShade(major: 87, name: 'Juniper Shadow', hex: '#28473D'),
  ReleaseShade(major: 88, name: 'Citrine Spark', hex: '#D6B838'),
  ReleaseShade(major: 89, name: 'Smoky Quartz', hex: '#574E4B'),
  ReleaseShade(major: 90, name: 'Platinum Frost', hex: '#D6DBE0'),
  ReleaseShade(major: 91, name: 'Marine Abyss', hex: '#143352'),
  ReleaseShade(major: 92, name: 'Ruby Ember', hex: '#8F1D34'),
  ReleaseShade(major: 93, name: 'Mint Tourmaline', hex: '#499E80'),
  ReleaseShade(major: 94, name: 'Tawny Ochre', hex: '#B87837'),
  ReleaseShade(major: 95, name: 'Electric Cobalt', hex: '#2C5BB5'),
  ReleaseShade(major: 96, name: 'Heather Velvet', hex: '#73537D'),
  ReleaseShade(major: 97, name: 'Boreal Spruce', hex: '#19453B'),
  ReleaseShade(major: 98, name: 'Solar Flare', hex: '#ED8E28'),
  ReleaseShade(major: 99, name: 'Astral Crown Gold', hex: '#F7D07A'),
];

/// Parses a tag or version input like `v2.0`, `2`, `2.1`, `2.1.0`, `99.0` into
/// a [ReleaseShade]. Point releases (`x.y` with `0 <= y <= 99`) inherit the
/// color shade of their major version.
ReleaseShade resolveReleaseShade(String rawVersion) {
  final cleaned = rawVersion.trim().replaceFirst(
    RegExp(r'^v', caseSensitive: false),
    '',
  );
  final match = RegExp(r'^(\d+)(?:\.(\d+))?(?:\.0)?$').firstMatch(cleaned);
  if (match == null) {
    throw FormatException(
      'Invalid release version "$rawVersion". Expected x.y (e.g. 17.0, 17.1).',
    );
  }
  final major = int.parse(match.group(1)!);
  final minorStr = match.group(2);
  final minor = minorStr == null ? 0 : int.parse(minorStr);
  if (major < 1) {
    throw FormatException('Major version must be >= 1 (got $major).');
  }
  if (minor < 0 || minor > 99) {
    throw FormatException(
      'Minor version must be between 0 and 99 (got $minor).',
    );
  }
  if (major <= kReleaseShades.length) {
    final base = kReleaseShades[major - 1];
    return ReleaseShade(
      major: base.major,
      minor: minor,
      name: base.name,
      hex: base.hex,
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
  return ReleaseShade(major: major, minor: minor, name: name, hex: '#4B3A6B');
}

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('Usage: dart run tool/release_metadata.dart <version|tag>');
    exit(2);
  }
  final shade = resolveReleaseShade(args.first);
  stdout.writeln('VERSION=${shade.version}');
  stdout.writeln('BUILD_NAME=${shade.buildName}');
  stdout.writeln('BUILD_NUMBER=${shade.buildNumber}');
  stdout.writeln('CODENAME=${shade.name}');
  stdout.writeln('HEX=${shade.hex}');
  stdout.writeln('SLUG=${shade.slug}');
  stdout.writeln('TITLE=${shade.releaseTitle}');
  stdout.writeln('APK_FILENAME=${shade.apkFilename}');
  stdout.writeln('DEB_FILENAME=${shade.debFilename}');
}
