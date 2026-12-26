/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:path/path.dart' as p;

import 'checks.dart';
import 'temp_dir.dart';

/// Compiles `bin/ciach.dart` to a kernel file, and returns the file's path.
/// The file is deleted after the tests of the file that calls this function.
///
/// `dart <path>` starts in a fraction of a second, while
/// `dart run bin/ciach.dart` compiles the CLI again on every run.
Future<String> compileCiachKernel() => compileCiach('kernel', 'ciach.dill');

/// Compiles `bin/ciach.dart` to a file with [name] in the [format] of `dart
/// compile`, and returns the file's path.
Future<String> compileCiach(String format, String name) async {
  final output = p.join(createTempDir().path, name);
  final result = await Process.run(Platform.resolvedExecutable, [
    'compile',
    format,
    p.join('bin', 'ciach.dart'),
    '-o',
    output,
  ]);
  checkProcess(result).exitCode.equals(0);
  return output;
}
