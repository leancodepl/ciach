import 'dart:io';

import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/files.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

/// Declarations importable by other packages, read from directives only.
final class PublicApi {
  PublicApi._(
    this._rootPath,
    this._inLib,
    this._libraryOf,
    this._visible,
    this.packages,
  );

  /// The API of the packages under [rootPath] that [exportedPackages] match:
  /// globs, relative to [rootPath], of the packages that packages outside the
  /// analysis import.
  ///
  /// When only the directory [scannedPath] in [rootPath] is scanned, a directory
  /// outside [scannedPath] that can't be listed is left out.
  factory PublicApi.scan(
    String rootPath, {
    required List<String> exportedPackages,
    String? scannedPath,
  }) {
    final tree = scanNestedTrees(
      rootPath: scannedPath ?? rootPath,
      outerRoot: rootPath,
    );
    final globs = [
      for (final pattern in exportedPackages) Glob(pattern, context: p.posix),
    ];
    final packages = {
      for (final dir in tree.packages.sorted())
        if (Directory(p.join(dir, 'lib')).existsSync())
          dir: globs.any((glob) => glob.matches(relativePosix(dir, rootPath))),
    };
    final libDirs = {
      for (final MapEntry(key: dir, value: exported) in packages.entries)
        if (exported) p.join(dir, 'lib'),
    };
    final libDirOf = _libDirOf(tree.dartFiles, libDirs);
    final resolver = PackageResolver();
    final libraries = {
      for (final path in libDirOf.keys)
        path: ?readSource(path)?.let(Directive.allIn).toList(),
    };
    final libraryOf = _libraryOfFiles(libraries, resolver);
    return ._(
      rootPath,
      libDirOf.keys.toSet(),
      libraryOf,
      _visibleNames(libraries, libraryOf, libDirOf, resolver),
      packages,
    );
  }

  /// The `lib/` each Dart file under one sits in: the nearest above it.
  static Map<String, String> _libDirOf(
    Set<String> dartFiles,
    Set<String> libDirs,
  ) => {
    for (final path in dartFiles)
      path: ?selfAndAncestors(path).firstWhereOrNull(libDirs.contains),
  };

  /// The library that each file belongs to, through parts of parts.
  static Map<String, String> _libraryOfFiles(
    Map<String, List<Directive>> libraries,
    PackageResolver packages,
  ) => {
    for (final MapEntry(key: path, value: directives) in libraries.entries)
      if (directives.none((directive) => directive.isPartOf))
        for (final file in filesOfLibrary(path, packages)) file: path,
  };

  /// The names each library exposes: all of a library outside `lib/src/`,
  /// then whatever exports pass on.
  static Map<String, _Names> _visibleNames(
    Map<String, List<Directive>> libraries,
    Map<String, String> libraryOf,
    Map<String, String> libDirOf,
    PackageResolver packages,
  ) {
    final visible = <String, _Names>{};
    final pending = <(String, _Names)>[
      for (final path in libraries.keys)
        if (!p.isWithin(p.join(libDirOf[path]!, 'src'), path))
          (path, _Names.all),
    ];
    while (pending.isNotEmpty) {
      final (library, names) = pending.removeLast();
      final merged = visible[library]?.union(names) ?? names;
      if (merged == visible[library]) {
        continue;
      }
      visible[library] = merged;
      pending.addAll([
        if (libraries[library] case final directives?)
          for (final directive in directives)
            if (directive.isExport)
              for (final target in directive.pathsFrom(library, packages))
                (libraryOf[target] ?? target, merged.through(directive)),
      ]);
    }
    return visible;
  }

  final String _rootPath;
  final Set<String> _inLib;
  final Map<String, String> _libraryOf;
  final Map<String, _Names> _visible;

  /// The directory of every package with a `lib/` under the root, with
  /// whether [PublicApi.scan]'s globs match it.
  final Map<String, bool> packages;

  /// Whether no package's API is part of this.
  bool get isEmpty => _inLib.isEmpty;

  /// Whether another package could import the file at [path]: one under a
  /// package's `lib/`, or anywhere outside the scanned root.
  bool isImportable(String path) =>
      !p.isWithin(_rootPath, path) || _inLib.contains(path);

  bool exposes(String path, String name) {
    final library = _libraryOf[path] ?? path;
    return !isPrivateName(name) && (_visible[library]?.admits(name) ?? false);
  }
}

/// The names a filter lets through: [shown] (all when `null`) less [hidden].
final class _Names {
  const _Names(this.shown, this.hidden);

  static const all = _Names(null, {});

  final Set<String>? shown;
  final Set<String> hidden;

  bool admits(String name) =>
      (shown?.contains(name) ?? true) && !hidden.contains(name);

  /// The names both let through.
  _Names intersection(_Names other) => switch ((shown, other.shown)) {
    (null, null) => .new(null, hidden.union(other.hidden)),
    (final a?, null) => .new(a.difference(other.hidden), const {}),
    (null, final b?) => .new(b.difference(hidden), const {}),
    (final a?, final b?) => .new(a.intersection(b), const {}),
  };

  /// The names that [export] passes on, out of these.
  _Names through(Directive export) =>
      all.intersection(.new(export.shown, export.hidden)).intersection(this);

  /// The names either lets through.
  _Names union(_Names other) => switch ((shown, other.shown)) {
    (null, null) => .new(null, hidden.intersection(other.hidden)),
    (final a?, null) => .new(null, other.hidden.difference(a)),
    (null, final b?) => .new(null, hidden.difference(b)),
    (final a?, final b?) => .new(a.union(b), const {}),
  };

  @override
  bool operator ==(Object other) =>
      other is _Names &&
      const SetEquality<String>().equals(shown, other.shown) &&
      const SetEquality<String>().equals(hidden, other.hidden);

  @override
  int get hashCode => Object.hash(
    const SetEquality<String>().hash(shown),
    const SetEquality<String>().hash(hidden),
  );
}
