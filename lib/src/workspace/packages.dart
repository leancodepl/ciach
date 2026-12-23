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

/// Walks [root], never entering a skipped directory. Paths are absolute and
/// normalized.
PackageTree scanPackageTree(String root) {
  final files = _filesUnder(.new(root));
  return (
    dartFiles: files.where((file) => file.endsWith('.dart')).toSet(),
    libDirs: {
      for (final file in files)
        if (p.basename(file) == 'pubspec.yaml') p.join(p.dirname(file), 'lib'),
    },
  );
}

/// Every file under [dir], never entering a skipped directory.
List<String> _filesUnder(Directory dir) => [
  for (final entity in dir.listSync(followLinks: false))
    if (entity is Directory && !isInSkippedDir(p.basename(entity.path)))
      ..._filesUnder(entity)
    else if (entity is File)
      p.normalize(entity.absolute.path),
];

/// The text of the file at [path]; `null` when it cannot be read.
String? readSource(String path) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException {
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
  late final _configDirByDir = CachedMap<String, String?>(_findConfigDir);
  late final _configByConfigDir = CachedMap<String, PackageConfig?>(
    (dir) => _read(_configFile(dir)),
  );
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
  PackageConfig? configOf(String dir) =>
      _configDirByDir[dir]?.let((configDir) => _configByConfigDir[configDir]);

  /// The nearest directory at or above [dir] with a package config.
  String? _findConfigDir(String dir) {
    final parent = p.dirname(dir);
    return switch ((_configFile(dir).existsSync(), parent == dir)) {
      (true, _) => dir,
      (_, true) => null,
      _ => _configDirByDir[parent],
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
      _configFile(root).existsSync() || workspaceRootOf(root) != null;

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
    final parent = p.dirname(root);
    final isListed =
        configOf(
          parent,
        )?.packages.any((it) => p.equals(it.root.toFilePath(), root)) ??
        false;
    return isListed ? _configDirByDir[parent] : null;
  }

  static File _configFile(String dir) =>
      .new(p.join(dir, '.dart_tool', 'package_config.json'));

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
/// or is part of, or [rootPath] itself. [rootPath] is absolute and normalized.
String defaultAnalysisRoot(String rootPath) {
  final packages = PackageResolver();
  return commonAncestor([
    rootPath,
    for (final package in {
      ?packages.packageRootOf(rootPath),
      ...scanPackageTree(rootPath).libDirs.map(p.dirname),
    })
      ?packages.workspaceRootOf(package),
  ]);
}

/// The roots of the packages under [root] that hold some of [files] and that
/// `pub get` hasn't run for, sorted. Files outside any package are ignored.
List<String> unresolvedPackages(Iterable<String> files, String root) {
  final packages = PackageResolver();
  final roots = {
    for (final file in files)
      if (packages.packageRootOf(p.dirname(file)) case final package?
          when p.equals(root, package) || p.isWithin(root, package))
        package,
  };
  return roots.whereNot(packages.isResolved).toList()..sort();
}

/// Thrown when some scanned packages haven't had `pub get`.
class UnresolvedPackagesException implements Exception {
  const UnresolvedPackagesException(this.packages);

  /// The paths of the packages, relative to the root and separated by `/`.
  /// The root itself is `.`.
  final List<String> packages;

  String get message {
    final these = pluralWord(packages.length, 'this package', 'these packages');
    final they = pluralWord(packages.length, 'it uses', 'they use');
    final them = pluralWord(packages.length, 'it', 'them');
    // Excluding the root would leave nothing to scan.
    final exclude = packages.contains('.')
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
