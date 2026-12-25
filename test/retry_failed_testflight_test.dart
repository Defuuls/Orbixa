import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('TestFlight retry decides from the release run and iOS job', () async {
    final result = await Process.run('python3', [
      'tool/retry_failed_testflight.py',
      '--self-test',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stdout, contains('self-test passed'));
  });
}
