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
  // The server only gets the files in dot directories that ciach opens. The
  // scan reports the directories that can't be listed.
  final opened = {
    for (final root in roots) ...filesUnder(.new(root), onUnlistable: (_) {}),
  };
  final directories = {
    for (final root in roots) ..._analyzedDirectories(root, {}),
    ...reachableFrom({
      ...roots,
      ...opened.map(p.dirname),
    }, (dir) => [if (!packageConfigFile(dir).existsSync()) p.dirname(dir)]),
  };
  return {
    for (final dir in directories)
      if (packageConfigFile(dir).path case final path)
        path: ?_withPath(path, opened),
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
String? _withPath(String path, Set<String> opened) => switch (_readJson(path)) {
  final Map<String, Object?> config
      when _isUsedFromOutside(path, config, opened) =>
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
/// [opened] has the files that ciach opens.
bool _isUsedFromOutside(
  String path,
  Map<String, Object?> config,
  Set<String> opened,
) {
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
        _mayImportFromOutside(dir, opened);
  } on FormatException {
    return true;
  } on FileSystemException {
    return true;
  }
}

/// Whether a Dart file in [dir], one of [opened] or another one that the server
/// analyzes, may name a file outside [dir] by its path, such as in
/// `import '../../shared.dart';`. That file uses the package config of [dir]
/// too.
bool _mayImportFromOutside(String dir, Set<String> opened) {
  final files = {
    for (final directory in _analyzedDirectories(dir, {}))
      for (final entity in _entitiesIn(directory))
        if (entity is File) entity.path,
    ...opened.where((file) => p.isWithin(dir, file)),
  };
  return files
      .where(_isDart)
      .any(
        (file) => _mayLeave(
          readSource(file) ?? '',
          depth: p.split(p.relative(file, from: dir)).length - 1,
        ),
      );
}

/// Whether a directive in [content] may name a file that is [depth]
/// directories up, or a file that [_mayImportFromOutside] doesn't read.
///
/// This looks for `../` in the text up to the end of each directive instead of
/// reading the URIs, because a URI can also be in a doc import or in several
/// strings.
bool _mayLeave(String content, {required int depth}) {
  var start = 0;
  for (final directive in Directive.allIn(content)) {
    final text = content.substring(start, directive.end);
    if ('../'.allMatches(text).length > depth ||
        _absoluteOrHiddenPath.hasMatch(text) ||
        directive.uris
            .map((uri) => uri.namedGroup('uri')!)
            .any((uri) => !uri.contains(':') && !_isDart(uri))) {
      return true;
    }
    start = directive.end;
  }
  return false;
}

/// The start of a URI with an absolute path, or a dot directory in a URI.
final _absoluteOrHiddenPath = RegExp(r'''['"](?:file:|/)|['"/]\.[^./'"]''');

bool _isDart(String path) => p.extension(path) == '.dart';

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
