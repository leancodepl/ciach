/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/report.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/ciach_kernel.dart';
import '../support/temp_package.dart';

void main() {
  test(
    '`writeRemovalReport` writes to stdout with the format `text`, and to stderr with every other format',
    () {
      const stdoutOnly = (out: 'Removed.\n', err: '');
      const stderrOnly = (out: '', err: 'Removed.\n');
      const expected = {
        'text': stdoutOnly,
        'json': stderrOnly,
        'github': stderrOnly,
        'gitlab': stderrOnly,
        'azure': stderrOnly,
        'teamcity': stderrOnly,
        'sarif': stderrOnly,
        'checkstyle': stderrOnly,
      };

      check({
        for (final format in expected.keys) format: _written(format),
      }).deepEquals(expected);
    },
  );

  test(
    'with `-f json --remove --force`, stdout is one JSON document and stderr says what was removed',
    () async {
      final kernel = await compileCiachKernel();
      final package = writeTempPackage('removal', {
        'lib/a.dart': 'void unused() {}',
      });

      final result = await Process.run(Platform.resolvedExecutable, [
        kernel,
        package.path,
        ...const ['--no-ci', '-f', 'json', '--remove', '--force'],
      ]);

      check(result, because: '${result.stderr}')
        ..exitCode.equals(0)
        ..stdout
            .has('JSON', jsonDecode)
            .isA<Map<String, Object?>>()['unused']
            .isA<List<Object?>>()
            .length
            .equals(1)
        ..stderr.contains('Removed 1 unused declaration');
    },
  );
}

/// Returns what [writeRemovalReport] writes for `Removed.` with [format].
({String out, String err}) _written(String format) {
  final out = StringBuffer();
  final err = StringBuffer();
  writeRemovalReport(
    .new(out: out, err: err),
    format,
    (style) => style.success('Removed.'),
  );
  return (out: '$out', err: '$err');
}
