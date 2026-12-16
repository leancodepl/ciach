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

import 'package:ciach/src/version.dart';
import 'package:test/test.dart';

import 'support/ciach_kernel.dart';

void main() {
  late String ciachKernel;

  setUpAll(() async => ciachKernel = await compileCiachKernel());

  test('--version prints the version and exits 0', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      ciachKernel,
      '--version',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stdout, 'ciach $ciachVersion\n');
  });

  test('--help leads with the version', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      ciachKernel,
      '--help',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stdout, startsWith('ciach $ciachVersion\n'));
  });
}
