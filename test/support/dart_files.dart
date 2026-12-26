/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:path/path.dart' as p;

/// The directories that hold the Dart code of the repository, except
/// `example/`, which holds the fixtures that ciach scans.
const dartRoots = [
  'bin',
  'lib',
  'test',
  'tool',
  'website/lib',
  'website/test',
  'website/tool',
];

/// Returns the Dart files in [directory] and the directories below it, except
/// those in `.dart_tool/`.
Iterable<File> dartFilesUnder(String directory) => Directory(directory)
    .listSync(recursive: true)
    .whereType<File>()
    .where(
      (file) =>
          p.extension(file.path) == '.dart' &&
          !p.split(file.path).contains('.dart_tool'),
    );
