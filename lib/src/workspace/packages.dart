import 'dart:io';

import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:ciach/src/workspace/file_discovery.dart';
import 'package:collection/collection.dart';
import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;

/// The Dart files under a root, and the `lib/` of every package there.
typedef PackageTree = ({Set<String> dartFiles, Set<String> libDirs});

/// Walks [root], never entering a skipped directory. Throws at a directory
/// that can't be listed, unless [skipUnlistable] leaves it out. Paths are
/// absolute and normalized.
PackageTree scanPackageTree(String root, {bool skipUnlistable = false}) {
  final files = filesUnder(
    .new(root),
    onUnlistable: skipUnlistable ? (_) {} : null,
  ).toList();
  return (
    dartFiles: files.where((file) => file.endsWith('.dart')).toSet(),
    libDirs: {
      for (final file in files)
        if (p.basename(file) == 'pubspec.yaml') p.join(p.dirname(file), 'lib'),
    },
  );
}

/// Scans [rootPath] and [outerRoot], a directory that contains it, as
/// [scanPackageTree] does. Each is scanned on its own, because [rootPath] may
/// be in a directory that a scan of [outerRoot] skips, such as `build`. A
/// directory that can't be listed is left out when only [outerRoot] holds it.
PackageTree scanNestedTrees({
  required String rootPath,
  required String outerRoot,
}) {
  final inner = scanPackageTree(rootPath);
  if (outerRoot == rootPath) {
    return inner;
  }
  final outer = scanPackageTree(outerRoot, skipUnlistable: true);
  return (
    dartFiles: {...inner.dartFiles, ...outer.dartFiles},
    libDirs: {...inner.libDirs, ...outer.libDirs},
  );
}

/// The Dart files that [scanNestedTrees] finds.
Set<String> dartFilesUnder({
  required String rootPath,
  required String analysisRoot,
}) => scanNestedTrees(rootPath: rootPath, outerRoot: analysisRoot).dartFiles;

/// The package config that `dart pub get` writes for the package in [dir].
File packageConfigFile(String dir) =>
    .new(p.join(dir, '.dart_tool', 'package_config.json'));

/// The text of the file at [path]; `null` when it cannot be read, after
/// passing the exception to [onUnreadable].
String? readSource(
  String path, {
  void Function(FileSystemException)? onUnreadable,
}) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException catch (e) {
    onUnreadable?.call(e);
    return null;
  }
}

final uriLiteral = RegExp(r'''r?(?<quote>['"])(?<uri>[^'"\n]*)\k<quote>''');

/// What [PackageResolver.resolve] returns for a `package:` URI no package
/// config lists.
const unknownPackage = '';

/// Resolves URIs as Dart does: `package:` ones through the
/// `.dart_tool/package_config.json` nearest the file that names them.
final class PackageResolver {
  late final _configByDir =
      CachedMap<String, ({String dir, PackageConfig? config})?>(_findConfig);
  late final _packageRootByDir = CachedMap<String, String?>(_findPackageRoot);

  /// [uri], written in [from], as an absolute path; [unknownPackage] for a
  /// package [from]'s config doesn't list; `null` for any other scheme.
  String? resolve(String uri, String from) => switch (Uri.tryParse(uri)) {
    Uri(scheme: 'package', pathSegments: [_, _, ...]) && final parsed =>
      _packagePath(parsed, from) ?? unknownPackage,
    Uri(scheme: '') && final parsed => p.normalize(
      p.join(p.dirname(from), p.fromUri(parsed)),
    ),
    _ => null,
  };

  String? _packagePath(Uri uri, String from) =>
      configOf(p.dirname(from))?.resolve(uri)?.toFilePath().let(p.normalize);

  /// The package config of [dir]: its own, or its nearest ancestor's, as in a
  /// pub workspace.
  PackageConfig? configOf(String dir) => _configByDir[dir]?.config;

  /// The package config of [dir] and the directory that holds it. The config is
  /// `null` when it can't be read.
  ({String dir, PackageConfig? config})? _findConfig(String dir) {
    final file = packageConfigFile(dir);
    final parent = p.dirname(dir);
    return switch ((file.existsSync(), parent == dir)) {
      (true, _) => (dir: dir, config: _read(file)),
      (_, true) => null,
      _ => _configByDir[parent],
    };
  }

  /// The root of the package that contains [dir], or `null` if there is none.
  ///
  /// The root is the nearest directory at or above [dir] with a
  /// `pubspec.yaml`.
  String? packageRootOf(String dir) => _packageRootByDir[dir];

  String? _findPackageRoot(String dir) {
    final parent = p.dirname(dir);
    return switch ((
      File(p.join(dir, 'pubspec.yaml')).existsSync(),
      parent == dir,
    )) {
      (true, _) => dir,
      (_, true) => null,
      _ => packageRootOf(parent),
    };
  }

  /// Whether `pub get` has run for the package at [root].
  ///
  /// This is true if the package has its own package config. It is also true
  /// if the package is a workspace member and the workspace's package config
  /// lists it. A parent package's config doesn't count, because it doesn't
  /// include this package's dev_dependencies.
  bool isResolved(String root) =>
      packageConfigFile(root).existsSync() || workspaceRootOf(root) != null;

  /// The root of the pub workspace that the package at [root] is a member of.
  /// In nested workspaces, this is the outermost one, the only one with a
  /// package config.
  ///
  /// This is `null` if the package is not a member, or if the workspace's
  /// package config is missing or doesn't list the package.
  String? workspaceRootOf(String root) {
    if (readYamlMap(p.join(root, 'pubspec.yaml'))?['resolution'] !=
        'workspace') {
      return null;
    }
    return switch (_configByDir[p.dirname(root)]) {
      (:final dir, :final config?)
          when config.packages.any(
            (package) => p.equals(package.root.toFilePath(), root),
          ) =>
        dir,
      _ => null,
    };
  }

  /// [file] parsed, skipping malformed entries; `null` when unreadable.
  static PackageConfig? _read(File file) {
    try {
      return .parseBytes(file.readAsBytesSync(), file.uri, onError: (_) {});
    } on FileSystemException {
      return null;
    }
  }
}

/// The directory to count references in when a scan of [rootPath] names no
/// analysis root: the root of the pub workspace whose members [rootPath] holds
/// or is part of, or else the root of the package that [rootPath] is in, or
/// [rootPath] itself when it is in no package. [rootPath] is absolute and
/// normalized.
String defaultAnalysisRoot(String rootPath) {
  final packages = PackageResolver();
  final package = packages.packageRootOf(rootPath);
  return commonAncestor([
    rootPath,
    ?package,
    for (final package in {
      ?package,
      for (final file in filesUnder(.new(rootPath)))
        if (p.basename(file) == 'pubspec.yaml') p.dirname(file),
    })
      ?packages.workspaceRootOf(package),
  ]);
}

/// The roots of the packages that hold some of [files] and that `pub get`
/// hasn't run for, sorted. Files outside any package are ignored.
List<String> unresolvedPackages(Iterable<String> files) {
  final packages = PackageResolver();
  final roots = {
    for (final file in files) ?packages.packageRootOf(p.dirname(file)),
  };
  return roots.whereNot(packages.isResolved).toList()..sort();
}

/// Thrown when some scanned packages haven't had `pub get`.
class UnresolvedPackagesException implements Exception {
  const UnresolvedPackagesException(this.packages);

  /// The paths of the packages, relative to the scanned root and separated by
  /// `/`. The scanned root itself is `.`, and a package that the scanned root
  /// is a directory of is `..`, `../..` and so on.
  final List<String> packages;

  String get message {
    final these = pluralWord(packages.length, 'this package', 'these packages');
    final they = pluralWord(packages.length, 'it uses', 'they use');
    final them = pluralWord(packages.length, 'it', 'them');
    // Excluding the package that the scanned root is in would leave nothing to
    // scan.
    final exclude =
        packages.any(
          (path) => const {'.', '..'}.contains(path.split('/').first),
        )
        ? ''
        : '\nTo skip $them instead, use `--exclude`.';
    return '''
Run `dart pub get` (or `flutter pub get`) in $these first:
${packages.map((package) => '  $package').join('\n')}
Without it, ciach would report code $they as unused.$exclude''';
  }

  @override
  String toString() => message;
}
