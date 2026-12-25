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

import 'support/ciach_kernel.dart';

void main() {
  late String ciachKernel;

  setUpAll(() async => ciachKernel = await compileCiachKernel());

  test('--version prints the version and exits 0', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      ciachKernel,
      '--version',
    ]);
    check(
      result.exitCode,
      because: '${result.stdout}\n${result.stderr}',
    ).equals(0);
    check(result.stdout).equals('ciach $ciachVersion\n');
  });

  test('--help leads with the version', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      ciachKernel,
      '--help',
    ]);
    check(
      result.exitCode,
      because: '${result.stdout}\n${result.stderr}',
    ).equals(0);
    check(result.stdout).isA<String>().startsWith('ciach $ciachVersion\n');
  });
}
