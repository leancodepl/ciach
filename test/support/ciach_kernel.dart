/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:path/path.dart' as p;

import 'temp_dir.dart';

/// Compiles `bin/ciach.dart` to a kernel file, and returns the file's path.
/// The file is deleted after the tests of the file that calls this function.
///
/// `dart <path>` starts in a fraction of a second, while
/// `dart run bin/ciach.dart` compiles the CLI again on every run.
Future<String> compileCiachKernel() async {
  final directory = createTempDir();
  final kernel = p.join(directory.path, 'ciach.dill');
  final result = await Process.run(Platform.resolvedExecutable, [
    'compile',
    'kernel',
    p.join('bin', 'ciach.dart'),
    '-o',
    kernel,
  ]);
  check(
    result.exitCode,
    because: '${result.stdout}\n${result.stderr}',
  ).equals(0);
  return kernel;
}
