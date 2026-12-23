import 'dart:io';

/// Lowest share of lines, in percent, that the tests may run. Raise it when
/// coverage rises. Lower it only with a reason in the pull request.
const double minimumCoverage = 70.5;

/// Lines run and lines found, added up from an lcov report.
({int hit, int found}) readCoverage(String lcov) {
  var hit = 0;
  var found = 0;
  for (final line in lcov.split('\n')) {
    if (line.startsWith('LH:')) hit += int.parse(line.substring(3).trim());
    if (line.startsWith('LF:')) found += int.parse(line.substring(3).trim());
  }
  return (hit: hit, found: found);
}

/// Fails when `flutter test --coverage` ran too few lines.
///
/// Usage: `dart run tool/check_coverage.dart [coverage/lcov.info]`
void main(List<String> args) {
  final file = File(args.isEmpty ? 'coverage/lcov.info' : args.first);
  if (!file.existsSync()) {
    stderr.writeln('No coverage report at ${file.path}.');
    exit(1);
  }
  final (:hit, :found) = readCoverage(file.readAsStringSync());
  if (found == 0) {
    stderr.writeln('The coverage report at ${file.path} is empty.');
    exit(1);
  }
  final percent = 100 * hit / found;
  final summary =
      'Tests run $hit of $found lines (${percent.toStringAsFixed(2)}%). '
      'The minimum is $minimumCoverage%.';
  if (percent < minimumCoverage) {
    stderr.writeln('$summary Add tests for the new code.');
    exit(1);
  }
  stdout.writeln(summary);
}
