/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/workspace/file_discovery.dart';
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
  final packages = {
    for (final root in {rootPath, analysisRoot}) ...{
      ..._withParents(root).where(_hasConfig),
      ..._analyzedPackages(root),
      // The server only gets the files in dot directories that ciach opens.
      // The scan reports the directories that can't be listed.
      for (final file in filesUnder(.new(root), onUnlistable: (_) {}))
        ..._withParents(p.dirname(file)).where(_hasConfig),
    },
  };
  return {for (final path in packages.map(_configPath)) path: ?_withPath(path)};
}

String _configPath(String dir) =>
    p.join(dir, '.dart_tool', 'package_config.json');

bool _hasConfig(String dir) => File(_configPath(dir)).existsSync();

/// Returns [dir] and every directory above it.
Iterable<String> _withParents(String dir) sync* {
  yield dir;
  final parent = p.dirname(dir);
  if (parent != dir) {
    yield* _withParents(parent);
  }
}

/// Returns the directories with a package config in [root] that the analysis
/// server may analyze: unlike a scan, also those in `build/` and behind
/// symbolic links, but not those in dot directories.
///
/// Lists a directory that several links lead to only once, and returns the
/// packages in it at the path of each link, because the options of the server
/// can exclude any of these paths.
Set<String> _analyzedPackages(String root) {
  final pathByResolved = <String, String>{};
  final otherPaths = <({String path, String listed})>[];
  final packages = <String>{};
  final pending = [root];
  while (pending.isNotEmpty) {
    final dir = pending.removeLast();
    try {
      final resolved = Directory(dir).resolveSymbolicLinksSync();
      if (pathByResolved[resolved] case final listed?) {
        otherPaths.add((path: dir, listed: listed));
        continue;
      }
      pathByResolved[resolved] = dir;
      if (_hasConfig(dir)) {
        packages.add(dir);
      }
      pending.addAll([
        for (final entity in Directory(dir).listSync())
          if (entity is Directory && !p.basename(entity.path).startsWith('.'))
            entity.path,
      ]);
    } on FileSystemException {
      // The server can't list the directory either.
    }
  }
  return {
    ...packages,
    for (final (:path, :listed) in otherPaths)
      for (final package in packages)
        if (package == listed || p.isWithin(listed, package))
          p.normalize(p.join(path, p.relative(package, from: listed))),
  };
}

/// The content of the JSON file at [path] with [path] added, or `null` when
/// the content isn't a JSON map.
String? _withPath(String path) {
  try {
    return switch (jsonDecode(File(path).readAsStringSync())) {
      final Map<String, Object?> config => jsonEncode({
        ...config,
        'ciachPath': path,
      }),
      _ => null,
    };
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}
