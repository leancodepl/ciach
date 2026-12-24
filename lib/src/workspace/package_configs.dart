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
import 'package:collection/collection.dart';
import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;

/// Returns the `package_config.json` files that apply to a file under
/// [rootPath] or [analysisRoot] and need their own path, with that path added,
/// keyed by path.
///
/// The analysis server keeps the references of each file in a cache on disk.
/// The key of a file has its own path and the content of the
/// `package_config.json`, but not the path of the files that it imports. A
/// package names itself there by the relative path `../`. So after a package
/// is copied, a file outside the copy that uses it, such as one in a `path:`
/// dependency, gets the references that the server found at the first path,
/// and the code that it uses in the copy looks unused. ciach sends the added
/// path to the server as an unsaved edit, so each copy gets a key of its own,
/// and the files on disk don't change.
///
/// The server then analyzes every dependency again, so a package config that
/// no such file can depend on is left out, and also one that can't be read or
/// parsed.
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

/// The content of the package config at [path] with [path] added, or `null`
/// when the content isn't a JSON map or doesn't need the path.
String? _withPath(String path) {
  try {
    return switch (readSource(path)?.let(jsonDecode)) {
      final Map<String, Object?> config when _isUsedFromOutside(path, config) =>
        jsonEncode({...config, 'ciachPath': path}),
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// Whether a package outside the directory that [config] at [path] applies to
/// may use a package in that directory. Also `true` when this can't be told.
bool _isUsedFromOutside(String path, Map<String, Object?> config) {
  final dartTool = p.dirname(path);
  final dependencies = _dependencies(p.join(dartTool, 'package_graph.json'));
  // Packages from pub and Flutter declare every package that they import. A
  // package from a path or from git may leave one out.
  final declaringRoots = [
    if (config case {'pubCache': final String uri})
      p.join(p.fromUri(uri), 'hosted'),
    if (config case {'flutterRoot': final String uri}) p.fromUri(uri),
  ];
  try {
    final rootOf = {
      for (final package in PackageConfig.parseJson(
        config,
        .file(path),
      ).packages)
        package.name: p.fromUri(package.root),
    };
    final inside = {
      for (final MapEntry(key: name, value: root) in rootOf.entries)
        if (_isWithin(p.dirname(dartTool), root)) name,
    };
    return rootOf.entries.any(
      (package) => switch (dependencies[package.key]) {
        null => true,
        _ when inside.contains(package.key) => false,
        final names =>
          names.any(inside.contains) ||
              declaringRoots.none((root) => _isWithin(root, package.value)),
      },
    );
  } on FormatException {
    return true;
  } on FileSystemException {
    return true;
  }
}

/// The dependencies of each package in the `package_graph.json` at [path],
/// which `dart pub get` writes next to the package config.
Map<String, List<Object?>> _dependencies(String path) {
  try {
    return {
      if (readSource(path)?.let(jsonDecode) case {
        'packages': final List<Object?> packages,
      })
        for (final package in packages)
          if (package case {
            'name': final String name,
            'dependencies': final List<Object?> dependencies,
          })
            name: dependencies,
    };
  } on FormatException {
    return const {};
  }
}

/// Whether [path] is [dir] or in it, both as written and with symbolic links
/// resolved.
bool _isWithin(String dir, String path) {
  bool holds(String dir, String path) =>
      p.equals(dir, path) || p.isWithin(dir, path);
  return holds(dir, path) &&
      holds(
        Directory(dir).resolveSymbolicLinksSync(),
        Directory(path).resolveSymbolicLinksSync(),
      );
}
