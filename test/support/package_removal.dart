/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;

import 'findings_in_source.dart';
import 'temp_dir.dart';
import 'temp_package.dart';

/// Returns what is left of a file with [source] after `--remove` deletes
/// [findings], which are in `lib.dart`, or `''` when it deletes the file.
String removeFrom(String source, List<UnusedDeclaration> findings) {
  final root = createTempDir()..write('lib.dart', source);
  removeDeclarations(findings, root.path);
  final file = File(p.join(root.path, 'lib.dart'));
  return file.existsSync() ? file.readAsStringSync() : '';
}

/// What `--remove` did to a package: the new content of each file that it
/// changed, or `null` for one that it deleted, and the result that it
/// returned.
typedef PackageRemoval = ({Map<String, String?> changes, RemovalResult result});

/// Writes a package `pkg` with [files], by path, removes the first
/// `void gone() {}` of each file that has one, and the [emptyFiles].
///
/// Checks that the result lists the files that were deleted, and no others.
PackageRemoval removeGone(
  Map<String, String> files, {
  List<String> emptyFiles = const [],
}) {
  const gone = 'void gone() {}';
  final root = writeTempPackage('pkg', files).path;
  final result = removeDeclarations(
    [
      for (final MapEntry(key: path, value: source) in files.entries)
        if (source.contains(gone)) findingOf(source, gone, filePath: path),
    ],
    root,
    emptyFiles: emptyFiles,
  );
  final contents = {
    for (final path in files.keys)
      path: switch (File(p.join(root, path))) {
        final file when file.existsSync() => file.readAsStringSync(),
        _ => null,
      },
  };
  check(
    result.deletedFiles.map((file) => file.filePath),
  ).unorderedEquals(files.keys.where((path) => contents[path] == null));
  return (
    changes: {
      for (final path in files.keys)
        if (contents[path] != files[path]) path: contents[path],
    },
    result: result,
  );
}
