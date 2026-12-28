import 'dart:io';

import 'package:ciach/src/model/removal_result.dart';
import 'package:ciach/src/remove/text_spans.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/doc_imports.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/files.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:petitparser/petitparser.dart';

final _log = Logger('ciach.remover');

/// Deletes the [paths] (absolute) left with only `library`/`import`/`part of`
/// directives, dropping the directives naming them under [rootPath]. Keeps one
/// that `export`s, owns a `part`, sits in a conditional import, or is named by
/// a directive whose annotations would be lost or by a `@docImport` that is not
/// the whole of a `///` line. Also keeps one that a deferred import names,
/// because `prefix.loadLibrary()` needs that import; `deferred` lists it.
///
/// `--remove` changes only the scanned package, so a file stays when one
/// outside [rootPath] but under [analysisRootPath] names it; `kept` lists it.
/// When [analysisRootPath] is `null`, it is the [defaultAnalysisRoot].
({List<DeletedFile> deleted, List<KeptFile> kept, List<KeptFile> deferred})
deleteEmptiedFiles(
  Set<String> paths,
  String rootPath, {
  String? analysisRootPath,
}) {
  if (paths.isEmpty) {
    return (deleted: const [], kept: const [], deferred: const []);
  }
  final root = rootPath.absoluteNormalized;
  final analysisRoot =
      analysisRootPath?.absoluteNormalized ?? defaultAnalysisRoot(root);
  final package = _Package(root, analysisRoot);
  final pending = paths.map(p.normalize).toSet();
  final deleted = <DeletedFile>[];
  final kept = <String, KeptFile>{};
  // Reads the current state of the files on each call.
  List<String> emptied() =>
      pending.where(package.isEmptied).whereNot(kept.containsKey).sorted();

  // Dropping a `part`/`export` line can empty that file in turn, and a deleted
  // file no longer keeps the files it names in a conditional import.
  var progressed = true;
  while (progressed) {
    progressed = false;
    for (final path in emptied()) {
      final outside = package.outsideFilesNaming(path);
      if (outside.isNotEmpty) {
        kept[path] = (
          filePath: relativePosix(path, root),
          namedIn: [
            for (final path in outside)
              relativeUsagePosix(path, root, analysisRoot),
          ],
        );
      } else if (_deleteUnlessBlocked(package, path, pending, root)
          case final file?) {
        deleted.add(file);
        progressed = true;
      }
    }
  }
  return (
    deleted: deleted,
    kept: [...kept.values],
    deferred: [
      for (final path in emptied())
        if (package.filesWithDeferredImportOf(path) case final importers
            when importers.isNotEmpty)
          (
            filePath: relativePosix(path, root),
            namedIn: [
              for (final importer in importers) relativePosix(importer, root),
            ],
          ),
    ],
  );
}

/// Deletes the emptied file at [path], dropping the directives and doc imports
/// that name it, and queueing the files of the directives in [pending]. `null`
/// when a directive or doc import blocks that.
DeletedFile? _deleteUnlessBlocked(
  _Package package,
  String path,
  Set<String> pending,
  String root,
) {
  final links = package.linksTo(path);
  if (links == null) {
    return null;
  }
  for (final MapEntry(key: importer, value: directives) in links.entries) {
    package.drop(importer, directives);
    pending.add(importer);
  }
  package.delete(path);
  final docImporters = package.dropDocImportsOf(path);
  pending.remove(path);
  final file = (
    filePath: relativePosix(path, root),
    unlinkedFrom: [
      for (final importer in {...links.keys, ...docImporters}.sorted())
        relativePosix(importer, root),
    ],
  );
  _log.fine(
    [
      'Deleted ${file.filePath}: nothing left but library/import/part-of directives.',
      if (file.unlinkedFrom.isNotEmpty)
        'Dropped the directives naming it from ${file.unlinkedFrom.join(', ')}.',
    ].join(' '),
  );
  return file;
}

enum _Link { none, droppable, blocking }

/// The Dart files of the package at a root, contents cached across the
/// rewrites, and the ones outside it that the analysis root holds.
final class _Package {
  factory _Package(String root, String analysisRoot) {
    final files = dartFilesUnder(rootPath: root, analysisRoot: analysisRoot);
    final inside = files.where((path) => p.isWithin(root, path)).toSet();
    return ._(inside, files.difference(inside));
  }

  _Package._(this._files, this._outsideFiles);

  final Set<String> _files;
  final Set<String> _outsideFiles;
  final _packages = PackageResolver();
  final _contents = CachedMap<String, String?>(readSource);
  late final _directives = CachedMap<String, List<Directive>>(
    (path) => content(path)?.let(Directive.allIn).toList() ?? const [],
  );

  late final _docImports = CachedMap<String, List<DocImport>>(
    (path) => content(path)?.let(DocImport.allIn) ?? const [],
  );

  String? content(String path) => _contents[path];

  /// The directives in [path], none when it can't be read.
  List<Directive> directives(String path) => _directives[path];

  /// Whether [isDirectiveOnly] holds for the file at [path].
  bool isEmptied(String path) =>
      content(path)?.let((content) => isDirectiveOnly(.of(content))) ?? false;

  /// The files outside the package with a directive or doc import that names
  /// [target], sorted.
  List<String> outsideFilesNaming(String target) => _outsideFiles
      .where(
        (path) => directives(path)
            .followedBy(
              _docImports[path].map((docImport) => docImport.directive),
            )
            .any((d) => _link(d, path, target) != .none),
      )
      .sorted();

  /// The files of the package with a deferred import of [target], sorted.
  List<String> filesWithDeferredImportOf(String target) => _files
      .where(
        (path) => directives(
          path,
        ).any((d) => d.isDeferred && _link(d, path, target) != .none),
      )
      .sorted();

  /// The directives that name [target], by file, or `null` when one of them, or a
  /// doc import of [target], can't be dropped.
  Map<String, List<Directive>>? linksTo(String target) {
    final links = <String, List<Directive>>{};
    for (final path in _files) {
      if (path == target) {
        continue;
      }
      if (_docImports[path].any(
        (docImport) => switch (_link(docImport.directive, path, target)) {
          .none => false,
          .blocking => true,
          .droppable => !docImport.isWholeLine,
        },
      )) {
        return null;
      }
      for (final directive in directives(path)) {
        switch (_link(directive, path, target)) {
          case .none:
            break;
          case .blocking:
            return null;
          case .droppable:
            links.putIfAbsent(path, () => []).add(directive);
        }
      }
      if (links[path] case final named?) {
        // Only a directive may take over the annotations of an `import`: they
        // would change what a declaration means, as `@internal` does.
        final isLast = identical(named.last, directives(path).last);
        if (named.any((d) => d.isAnnotated && (!d.isImport || isLast))) {
          return null;
        }
      }
    }
    return links;
  }

  _Link _link(Directive directive, String from, String target) {
    var link = _Link.none;
    for (final uri in directive.uris) {
      final resolved = _packages.resolve(uri, from);
      if (resolved == null) {
        continue;
      }
      if (resolved == target) {
        link = .droppable;
      } else if (resolved == unknownPackage && _libPathMatches(uri, target)) {
        return .blocking;
      }
    }
    if (link == .none) {
      return link;
    }
    return directive.isPartOf || directive.isConditional || directive.isDeferred
        ? .blocking
        : link;
  }

  /// Whether an unknown package's [uri] could still mean [target].
  static bool _libPathMatches(String uri, String target) {
    final libRelative = uri.substring(uri.indexOf('/') + 1);
    return p.posix.joinAll(p.split(target)).endsWith('/lib/$libRelative');
  }

  /// Drops [dropped], in source order, from the file at [path]. A line goes
  /// with its last directive. Annotations stay, because `@TestOn('vm')` above
  /// the first `import` applies to the whole file.
  void drop(String path, List<Directive> dropped) {
    final source = content(path);
    if (source == null) {
      return;
    }
    var updated = source;
    // From the last one on, so that the offsets before it stay valid.
    for (final directive in dropped.reversed) {
      final Directive(:start, :end, :isAnnotated) = directive;
      var before = updated.substring(0, start);
      if (!isAnnotated) {
        before = before.replaceFirst(_blankAtEnd, '');
      }
      var next = end;
      if (isAnnotated || before.isEmpty || before.endsWith('\n')) {
        next = consumeLineEnd(updated, end);
        // Another directive follows on the same line.
        if (next == end) {
          next = skipSameLineBlank(updated, end);
        }
      }
      updated = '$before${updated.substring(next)}';
    }
    _write(path, updated);
  }

  /// Drops the doc imports of [target], and returns the paths of the files that
  /// had one.
  Set<String> dropDocImportsOf(String target) {
    final changed = <String>{};
    for (final path in _files) {
      // What goes with a doc import depends on the lines around it, so each
      // one is removed from the text that the one before it left.
      DocImport? next() => _docImports[path].firstWhereOrNull(
        (docImport) => _link(docImport.directive, path, target) != .none,
      );
      for (var docImport = next(); docImport != null; docImport = next()) {
        final source = content(path)!;
        final (:start, :end) = docImport.removedCode;
        _write(
          path,
          source.replaceRange(start, consumeLineEnd(source, end), ''),
        );
        changed.add(path);
      }
    }
    return changed;
  }

  void _write(String path, String content) {
    File(path).writeAsStringSync(content);
    _contents[path] = content;
    _directives.invalidate(path);
    _docImports.invalidate(path);
  }

  void delete(String path) {
    File(path).deleteSync();
    _files.remove(path);
    _contents[path] = null;
    _directives[path] = const [];
    _docImports[path] = const [];
  }
}

/// The spaces and tabs at the end of a text.
final _blankAtEnd = pattern(' \t').plus().end().toPattern();
