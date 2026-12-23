import 'package:clock/clock.dart';

/// `2026-12-23 14:05`, in local time.
String formatPostTime(DateTime dt) {
  final local = dt.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}

/// `820 KB`, `1.5 MB`. Zero or less is `0 B`.
String formatBytes(int bytes) {
  const kb = 1024, mb = 1024 * kb, gb = 1024 * mb;
  if (bytes <= 0) return '0 B';
  if (bytes < kb) return '$bytes B';
  if (bytes < mb) return '${(bytes / kb).toStringAsFixed(0)} KB';
  if (bytes < gb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / gb).toStringAsFixed(2)} GB';
}

/// `4m`, `3h`, `12d`, as shown after a name. A time to come is `now`.
String formatShortAge(DateTime dt) {
  final age = clock.now().difference(dt);
  if (age.inMinutes < 1) return 'now';
  if (age.inMinutes < 60) return '${age.inMinutes}m';
  if (age.inHours < 24) return '${age.inHours}h';
  if (age.inDays < 30) return '${age.inDays}d';
  if (age.inDays < 365) return '${age.inDays ~/ 30}mo';
  return '${age.inDays ~/ 365}y';
}

/// `4m ago`, or `just now`.
String formatAge(DateTime dt) {
  final age = formatShortAge(dt);
  return age == 'now' ? 'just now' : '$age ago';
}
