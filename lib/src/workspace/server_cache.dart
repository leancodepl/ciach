/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/doc_imports.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/util/reachability.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;

/// Returns the unsaved edits, by path, that keep the analysis server from
/// using what it cached for a copy of a package in place of the package under
/// [rootPath] or [analysisRoot].
///
/// The server keeps the references of each file in a cache on disk. The key of
/// a file has its own path, its content and the content of the
/// `package_config.json`, but not the path of the files that it imports. A
/// package names itself in its `package_config.json` by the relative path
/// `../`. So after a package is copied, a file outside the copy that uses it,
/// such as one in a `path:` dependency, gets the references that the server
/// found at the first path, and the code that it uses in the copy looks unused.
///
/// Each edit adds the path of the package to a file whose content is in a key.
/// When ciach can tell which files outside the copy may use it, and opens none
/// of them itself, it adds a comment at the end of each one, which moves no
/// code. Otherwise, it changes the `package_config.json`, and the server then
/// analyzes every dependency again.
Map<String, String> editsWithPath({
  required String rootPath,
  required String analysisRoot,
}) {
  final roots = {rootPath, analysisRoot};
  // The server only gets the files in dot directories that ciach opens.
  final opened = dartFilesUnder(rootPath: rootPath, analysisRoot: analysisRoot);
  final directories = {
    for (final root in roots) ..._analyzedDirectories(root, {}),
    ...reachableFrom({
      ...roots,
      ...opened.map(p.dirname),
    }, (dir) => [if (!packageConfigFile(dir).existsSync()) p.dirname(dir)]),
  };
  final configs = <String, String>{};
  final contents = <String, String>{};
  final dirsByFile = <String, List<String>>{};
  for (final dir in directories) {
    final path = packageConfigFile(dir).path;
    // Without a package config that it can parse, the server finds no package.
    if (_readJson(path) case final Map<String, Object?> config) {
      if (_filesThatMayUseCopy(dir, config, opened) case final files?) {
        contents.addAll(files);
        for (final file in files.keys) {
          (dirsByFile[file] ??= []).add(dir);
        }
      } else {
        configs[path] = jsonEncode({...config, 'ciachPath': path});
      }
    }
  }
  return {
    ...configs,
    for (final MapEntry(key: file, value: dirs) in dirsByFile.entries)
      file: '${contents[file]}\n// ciach ${jsonEncode(dirs)}\n',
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

/// The decoded content of the JSON file at [path], or `null` when it can't be
/// read or parsed.
Object? _readJson(String path) {
  try {
    return readSource(path)?.let(jsonDecode);
  } on FormatException {
    return null;
  }
}

/// Returns the content of the files, by path, that can keep their own path
/// while the path of a package that they may use changes with [dir], according
/// to [config], the package config of [dir]. Returns `null` when ciach can't
/// tell, or when [opened], the Dart files that it opens as they are on disk,
/// has one of those files.
Map<String, String>? _filesThatMayUseCopy(
  String dir,
  Map<String, Object?> config,
  Set<String> opened,
) {
  try {
    final packages = {
      for (final package in PackageConfig.parseJson(
        config,
        packageConfigFile(dir).uri,
      ).packages)
        package.name: package,
    };
    final libs = packages.map(
      (name, package) => .new(name, _pathOf('${package.packageUriRoot}')),
    );
    if (_mayImportFromOutside(dir, libs.values.toSet(), opened)) {
      return null;
    }
    final contents = CachedMap<String, Map<String, String>>(
      (name) => _libraryFiles(libs[name]!),
    );
    final dependencies = _dependencies(dir, config, packages, contents);
    final levels = _levelsUp(config);
    // A file can use code of a package that it doesn't import, through an
    // inferred type.
    final files = {
      for (final MapEntry(key: name, value: level) in levels.entries)
        if (reachableFrom(
          [name],
          (user) => dependencies[user].where(packages.containsKey),
        ).any((used) => levels[used]! < level))
          ...contents[name],
    };
    return files.keys.any(opened.contains) ? null : files;
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}

/// Returns how many directories up from [config], a package config, the path
/// of each package goes. The count is infinite for an absolute path.
///
/// When a directory that has the package config is copied, the paths that stay
/// in the directory change, and those that leave it don't. So the path of a
/// package can only change without the path of another one that goes up
/// further.
Map<String, num> _levelsUp(Map<String, Object?> config) => {
  if (config['packages'] case final List<Object?> packages)
    for (final package in packages)
      if (package case {
        'name': final String name,
        'rootUri': final String rootUri,
      })
        name: switch (Uri.parse(rootUri)) {
          Uri(hasScheme: true) || Uri(hasAbsolutePath: true) => double.infinity,
          Uri(:final path) =>
            p.url
                .split(p.url.normalize(path))
                .takeWhile((segment) => segment == '..')
                .length,
        },
};

/// Returns the names of the packages that each of [packages] depends on,
/// according to the package graph of [dir] and [config], its package config.
///
/// Packages from pub and Flutter declare every package that they import. A
/// package from a path or from git may leave one out, so the packages that its
/// files, in [contents], name are added.
CachedMap<String, Set<String>> _dependencies(
  String dir,
  Map<String, Object?> config,
  Map<String, Package> packages,
  CachedMap<String, Map<String, String>> contents,
) {
  final declared = _declaredDependencies(dir);
  final declaringRoots = [
    if (config['pubCache'] case final String uri)
      p.join(_pathOf(uri), 'hosted'),
    if (config['flutterRoot'] case final String uri) _pathOf(uri),
  ];
  return .new(
    (name) => {
      ...?declared[name],
      if (!declared.containsKey(name) ||
          declaringRoots.none(
            (root) => _isWithin(root, _pathOf('${packages[name]!.root}')),
          ))
        for (final content in contents[name].values)
          for (final uri in _urisIn(content))
            if (uri.startsWith('package:'))
              p.url.split(uri).first.substring('package:'.length),
    },
  );
}

/// Returns the content of the Dart files in [lib], the `lib` directory of a
/// package, by path.
///
/// Throws a [FileSystemException] when a file can't be read or may import a
/// file that isn't in the result.
Map<String, String> _libraryFiles(String lib) {
  final directory = Directory(lib);
  if (!directory.existsSync()) {
    return const {};
  }
  return {
    for (final entity in directory.listSync(recursive: true))
      if (entity is File && _isDart(entity.path))
        entity.path: switch (entity.readAsStringSync()) {
          final content when _urisIn(content).any(_leavesLibrary) =>
            throw FileSystemException('May import another file', entity.path),
          final content => content,
        },
  };
}

/// Whether a Dart file in [dir] may name a file outside [dir] by its path, such
/// as in `import '../../shared.dart';`. That file uses the package config of
/// [dir] too. Reads the files that the server analyzes and those of [opened].
/// [libs] has the `lib` directories of the packages.
bool _mayImportFromOutside(String dir, Set<String> libs, Set<String> opened) {
  final files = {
    for (final directory in _analyzedDirectories(dir, {}))
      for (final entity in _entitiesIn(directory))
        if (entity is File && _isDart(entity.path)) entity.path,
    ...opened.where((file) => p.isWithin(dir, file)),
  };
  return files.any((file) {
    final uris = _urisIn(readSource(file) ?? '');
    if (libs.any((lib) => p.isWithin(lib, file))) {
      return uris.any(_leavesLibrary);
    }
    final depth = p.split(p.relative(file, from: dir)).length - 1;
    return uris.any(
      (uri) =>
          _leavesLibrary(uri) ||
          '../'.allMatches(uri).length > depth ||
          _isAbsoluteOrHidden(uri),
    );
  });
}

/// The URIs in the directives and the doc imports of [content].
Iterable<String> _urisIn(String content) => Directive.allIn(content)
    .followedBy(
      DocImport.allIn(content).map((docImport) => docImport.directive),
    )
    .expand((directive) => directive.uris);

/// Whether [uri], which a file in the `lib` directory of a package names, is a
/// `file:` URI, or one of a file that isn't a Dart file, which ciach doesn't
/// read. A relative path can't leave `lib`: `../` in `package:a/b.dart` stays
/// at `package:a/`.
bool _leavesLibrary(String uri) =>
    uri.startsWith('file:') ||
    !const {'', '.dart'}.contains(p.url.extension(uri));

/// Whether [uri] is an absolute path, or has a dot directory in it.
bool _isAbsoluteOrHidden(String uri) =>
    uri.startsWith('/') ||
    p.url
        .split(uri)
        .any((name) => name.startsWith('.') && name != '.' && name != '..');

bool _isDart(String path) => p.extension(path) == '.dart';

/// The path of the `file:` URI [uri].
///
/// Throws a [FormatException] for any other URI.
String _pathOf(String uri) => switch (Uri.parse(uri)) {
  final uri when uri.isScheme('file') => p.fromUri(uri),
  _ => throw FormatException('Not a file: URI', uri),
};

/// The dependencies of each package in the `package_graph.json` that
/// `dart pub get` writes next to the package config of [dir].
Map<String, Set<String>> _declaredDependencies(String dir) => {
  if (_readJson(p.join(dir, '.dart_tool', 'package_graph.json')) case {
    'packages': final List<Object?> packages,
  })
    for (final package in packages)
      if (package case {
        'name': final String name,
        'dependencies': final List<Object?> dependencies,
      })
        name: dependencies.whereType<String>().toSet(),
};

/// Whether [path] is [dir] or in it, both as written and with symbolic links
/// resolved.
bool _isWithin(String dir, String path) =>
    analysisRootContains(dir, path) &&
    analysisRootContains(
      Directory(dir).resolveSymbolicLinksSync(),
      Directory(path).resolveSymbolicLinksSync(),
    );
