import 'package:flutter_test/flutter_test.dart';

import '../tool/check_coverage.dart';

void main() {
  test('adds up every file in the report', () {
    final coverage = readCoverage(
      'SF:lib/a.dart\nDA:1,1\nLF:10\nLH:7\nend_of_record\n'
      'SF:lib/b.dart\nLF:30\nLH:3\nend_of_record\n',
    );
    expect(coverage, (hit: 10, found: 40));
  });

  test('an empty report has no lines', () {
    expect(readCoverage(''), (hit: 0, found: 0));
  });
}
