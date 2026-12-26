/*
 * AI-Provenance:
 *   model: claude-opus-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/version.dart';
import 'package:test/scaffolding.dart';

import 'support/checks.dart';
import 'support/ciach_kernel.dart';

void main() {
  late String ciachKernel;

  setUpAll(() async => ciachKernel = await compileCiachKernel());

  /// Runs ciach with [flag], and returns a check of the result.
  Future<Subject<ProcessResult>> checkCiach(String flag) async {
    final result = await Process.run(Platform.resolvedExecutable, [
      ciachKernel,
      flag,
    ]);
    return checkProcess(result);
  }

  test('--version prints the version and exits 0', () async {
    (await checkCiach('--version'))
      ..exitCode.equals(0)
      ..stdout.equals('ciach $ciachVersion\n');
  });

  test('--help leads with the version', () async {
    (await checkCiach('--help'))
      ..exitCode.equals(0)
      ..stdout.startsWith('ciach $ciachVersion\n');
  });
}
