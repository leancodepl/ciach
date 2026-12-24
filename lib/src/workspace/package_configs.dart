/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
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
    }, (dir) => [if (!packageConfigFile(dir).existsSync()) p.dirname(dir)]),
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
  try {
    if (!entered.add(Directory(dir).resolveSymbolicLinksSync())) {
      return;
    }
  } on FileSystemException {
    return;
  }
  for (final child in _entitiesIn(dir)) {
    if (child is Directory && !p.basename(child.path).startsWith('.')) {
      yield* _analyzedDirectories(child.path, entered);
    }
  }
}

/// The files and directories in [dir], or none when it can't be listed.
List<FileSystemEntity> _entitiesIn(String dir) {
  try {
    return Directory(dir).listSync();
  } on FileSystemException {
    return const [];
  }
}

/// The content of the package config at [path] with [path] added, or `null`
/// when the content isn't a JSON map or doesn't need the path.
String? _withPath(String path) => switch (_readJson(path)) {
  final Map<String, Object?> config when _isUsedFromOutside(path, config) =>
    jsonEncode({...config, 'ciachPath': path}),
  _ => null,
};

/// The decoded content of the JSON file at [path], or `null` when it can't be
/// read or parsed.
Object? _readJson(String path) {
  try {
    return readSource(path)?.let(jsonDecode);
  } on FormatException {
    return null;
  }
}

/// Whether a file outside the directory that [config] at [path] applies to may
/// use a package in that directory. Also `true` when this can't be told.
bool _isUsedFromOutside(String path, Map<String, Object?> config) {
  final dartTool = p.dirname(path);
  final dir = p.dirname(dartTool);
  final dependencies = _dependencies(p.join(dartTool, 'package_graph.json'));
  try {
    // Packages from pub and Flutter declare every package that they import. A
    // package from a path or from git may leave one out.
    final declaringRoots = [
      if (config['pubCache'] case final String uri)
        p.join(_pathOf(uri), 'hosted'),
      if (config['flutterRoot'] case final String uri) _pathOf(uri),
    ];
    final rootOf = {
      for (final package in PackageConfig.parseJson(
        config,
        .file(path),
      ).packages)
        package.name: _pathOf('${package.root}'),
    };
    final inside = {
      for (final MapEntry(key: name, value: root) in rootOf.entries)
        if (_isWithin(dir, root)) name,
    };
    return rootOf.entries.any(
          (package) => switch (dependencies[package.key]) {
            null => true,
            _ when inside.contains(package.key) => false,
            final names =>
              names.any(inside.contains) ||
                  declaringRoots.none((root) => _isWithin(root, package.value)),
          },
        ) ||
        _importsFromOutside(dir);
  } on FormatException {
    return true;
  } on FileSystemException {
    return true;
  }
}

/// Whether a Dart file in [dir] names a file outside [dir] by its path, such as
/// in `import '../../shared.dart';`. That file uses the package config of [dir]
/// too.
bool _importsFromOutside(String dir) {
  final files = {
    for (final directory in _analyzedDirectories(dir, {}))
      for (final entity in _entitiesIn(directory))
        if (entity is File) entity.path,
    ...filesUnder(.new(dir), onUnlistable: (_) {}),
  };
  return files
      .where((file) => p.extension(file) == '.dart')
      .any(
        (file) => _uriLiteralsIn(readSource(file) ?? '')
            .map((uri) => Uri.file(file).resolve(uri.namedGroup('uri')!))
            .any(
              (uri) => uri.isScheme('file') && !p.isWithin(dir, p.fromUri(uri)),
            ),
      );
}

/// The URIs that the directives in [content] name, with those of the doc
/// imports, which the server follows too.
Iterable<RegExpMatch> _uriLiteralsIn(String content) => [
  for (final directive in Directive.allIn(content)) ...directive.uris,
  for (final docImport in _docImport.allMatches(content))
    ?uriLiteral.matchAsPrefix(content, docImport.end) as RegExpMatch?,
];

final _docImport = RegExp(r'@docImport\s+');

/// The path of the `file:` URI [uri].
///
/// Throws a [FormatException] for any other URI.
String _pathOf(String uri) => switch (Uri.parse(uri)) {
  final uri when uri.isScheme('file') => p.fromUri(uri),
  _ => throw FormatException('Not a file: URI', uri),
};

/// The dependencies of each package in the `package_graph.json` at [path],
/// which `dart pub get` writes next to the package config.
Map<String, List<Object?>> _dependencies(String path) => {
  if (_readJson(path) case {'packages': final List<Object?> packages})
    for (final package in packages)
      if (package case {
        'name': final String name,
        'dependencies': final List<Object?> dependencies,
      })
        name: dependencies,
};

/// Whether [path] is [dir] or in it, both as written and with symbolic links
/// resolved.
bool _isWithin(String dir, String path) =>
    analysisRootContains(dir, path) &&
    analysisRootContains(
      Directory(dir).resolveSymbolicLinksSync(),
      Directory(path).resolveSymbolicLinksSync(),
    );
