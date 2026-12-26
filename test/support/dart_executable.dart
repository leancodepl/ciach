/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:path/path.dart' as p;

/// Writes a `dart` executable to [directory] that runs the shell commands
/// [script], and returns its path.
String writeDartExecutable(Directory directory, String script) {
  final path = p.join(directory.path, 'dart');
  File(path).writeAsStringSync('#!/bin/sh\n$script\n');
  Process.runSync('chmod', ['+x', path]);
  return path;
}

/// Writes a `dart` executable to [directory] that runs the Dart [program] with
/// [arguments] and then its own arguments, and returns its path.
String writeDartProxy(
  Directory directory,
  String program, {
  List<String> arguments = const [],
}) {
  final command = [
    for (final part in [Platform.resolvedExecutable, program, ...arguments])
      "'${part.replaceAll("'", r"'\''")}'",
  ].join(' ');
  return writeDartExecutable(directory, 'exec $command "\$@"');
}
