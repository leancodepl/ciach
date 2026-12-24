/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/reachability.dart';
import 'package:ciach/src/workspace/file_discovery.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;

/// Returns every `package_config.json` that applies to a file under [rootPath]
/// or [analysisRoot], with its own path added, keyed by path.
///
/// The analysis server keeps the references of each file in a cache on disk.
/// The key has the content of the `package_config.json`, but not its path. A
/// package names itself there by the relative path `../`, so a copy of the
/// package gets the references that the server found at the first path, and
/// its code looks unused. ciach sends the added path to the server as an
/// unsaved edit, so each copy gets a key of its own, and the files on disk
/// don't change.
///
/// Leaves out a file that can't be read or parsed.
Map<String, String> packageConfigsWithPath({
  required String rootPath,
  required String analysisRoot,
}) {
  final roots = {rootPath, analysisRoot};
  final directories = {
    for (final root in roots) ..._analyzedDirectories(root, {}),
    // The server only gets the files in dot directories that ciach opens.
    // The scan reports the directories that can't be listed.
    ...reachableFrom({
      ...roots,
      for (final root in roots)
        for (final file in filesUnder(.new(root), onUnlistable: (_) {}))
          p.dirname(file),
    }, (dir) => [p.dirname(dir)]),
  };
  return {
    for (final dir in directories)
      if (packageConfigFile(dir).path case final path) path: ?_withPath(path),
  };
}

/// Returns [dir] and the directories under it that the analysis server
/// analyzes: unlike a scan, also `build/` and what symbolic links lead to, but
/// no dot directories. Like the server, enters a directory that several links
/// lead to only once: [entered] has the resolved paths of those that it
/// entered.
Iterable<String> _analyzedDirectories(String dir, Set<String> entered) sync* {
  yield dir;
  final List<Directory> children;
  try {
    if (!entered.add(Directory(dir).resolveSymbolicLinksSync())) {
      return;
    }
    children = Directory(dir).listSync().whereType<Directory>().toList();
  } on FileSystemException {
    return;
  }
  for (final child in children) {
    if (!p.basename(child.path).startsWith('.')) {
      yield* _analyzedDirectories(child.path, entered);
    }
  }
}

/// The content of the JSON file at [path] with [path] added, or `null` when
/// the content isn't a JSON map.
String? _withPath(String path) {
  try {
    return switch (readSource(path)?.let(jsonDecode)) {
      final Map<String, Object?> config => jsonEncode({
        ...config,
        'ciachPath': path,
      }),
      _ => null,
    };
  } on FormatException {
    return null;
  }
}
