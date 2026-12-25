import 'dart:io';

import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;

final _log = Logger('ciach.finder');

/// Notes, for `-v`, the packages outside the [analysisRoot] that depend on
/// the package at [rootPath] by `path:`: their uses are not counted, so what
/// only they use is reported as unused. Not a warning, as scanning a
/// package on its own can be the point; an explicit --analysis-root, even the
/// package itself, says it is.
void notePathDependents({
  required String rootPath,
  required String analysisRoot,
}) {
  final dependents = pathDependentsOutside(rootPath, analysisRoot);
  if (dependents.isEmpty) {
    return;
  }
  final common = commonAncestor([analysisRoot, ...dependents]);
  _log.config(
    'Not counting uses in ${dependents.map(p.relative).join(', ')}, which depend on this package by `path:`: `--analysis-root ${p.relative(common)}` counts them, `--analysis-root ${p.relative(analysisRoot)}` silences this.',
  );
}

/// The packages in the git repository holding [rootPath], outside the
/// [analysisRoot], that depend on the package at [rootPath] by `path:`: their
/// uses of it are invisible to the run. Both paths are absolute and
/// normalized. Empty outside a git repository.
List<String> pathDependentsOutside(String rootPath, String analysisRoot) {
  if (readPubspec(rootPath).yaml == null) {
    return const [];
  }
  final repository = _repositoryOf(rootPath);
  if (repository == null ||
      p.equals(analysisRoot, repository) ||
      p.isWithin(analysisRoot, repository)) {
    return const [];
  }
  return [
    for (final libDir in scanPackageTree(
      repository,
      skipUnlistable: true,
    ).libDirs.toList()..sort())
      if (p.dirname(libDir) case final dir
          when !p.equals(dir, analysisRoot) &&
              !p.isWithin(analysisRoot, dir) &&
              _dependsByPath(dir, rootPath))
        dir,
  ];
}

/// The nearest directory at or above [dir] with a `.git`.
String? _repositoryOf(String dir) {
  for (var current = dir; ; current = p.dirname(current)) {
    if (FileSystemEntity.typeSync(p.join(current, '.git')) != .notFound) {
      return current;
    }
    if (p.dirname(current) == current) {
      return null;
    }
  }
}

/// Whether the pubspec in [dir] depends on the package at [target] by
/// `path:`.
bool _dependsByPath(String dir, String target) {
  final pubspec = readPubspec(dir).yaml;
  for (final section in const [
    'dependencies',
    'dev_dependencies',
    'dependency_overrides',
  ]) {
    if (pubspec?[section] case final Map<Object?, Object?> deps) {
      for (final dep in deps.values) {
        if (dep case {
          'path': final String path,
        } when p.equals(p.normalize(p.join(dir, path)), target)) {
          return true;
        }
      }
    }
  }
  return false;
}
