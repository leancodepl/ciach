import 'dart:io';

import 'package:ciach/src/model/removal_result.dart';
import 'package:ciach/src/remove/text_spans.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;

final _log = Logger('ciach.remover');

/// Deletes the [paths] (absolute) left with only `library`/`import`/`part of`
/// directives, dropping the directives naming them under [rootPath]. One that
/// `export`s, owns a `part`, sits in a conditional import, or is named by a
/// directive whose annotations would be lost stays. So does one that a file
/// outside [rootPath] but under [analysisRootPath] names, because `--remove`
/// changes only the scanned package; `kept` lists it. When [analysisRootPath]
/// is `null`, it is the [defaultAnalysisRoot].
({List<DeletedFile> deleted, List<KeptFile> kept}) deleteEmptiedFiles(
  Set<String> paths,
  String rootPath, {
  String? analysisRootPath,
}) {
  if (paths.isEmpty) {
    return (deleted: const [], kept: const []);
  }
  final root = rootPath.absoluteNormalized;
  final analysisRoot =
      analysisRootPath?.absoluteNormalized ?? defaultAnalysisRoot(root);
  final package = _Package(root, analysisRoot);
  final pending = paths.map(p.normalize).toSet();
  final deleted = <DeletedFile>[];
  final kept = <String, KeptFile>{};

  // Dropping a `part`/`export` line can empty that file in turn, and a deleted
  // file no longer keeps the files it names in a conditional import.
  var progressed = true;
  while (progressed) {
    progressed = false;
    final emptied = pending.where(package.isEmptied);
    for (final path in emptied.whereNot(kept.containsKey).sorted()) {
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
  return (deleted: deleted, kept: [...kept.values]);
}

/// Deletes the emptied file at [path], dropping the directives naming it and
/// queueing their files in [pending]. `null` when a directive blocks that.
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
  pending.remove(path);
  final file = (
    filePath: relativePosix(path, root),
    unlinkedFrom: [
      for (final importer in links.keys.sorted()) relativePosix(importer, root),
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
  _Package(String root, String analysisRoot)
    : _files = scanPackageTree(root).dartFiles,
      _outsideFiles = {
        // Scanned on its own: the root may be in a directory that a scan of
        // the analysis root skips, such as `build`.
        for (final path in scanPackageTree(analysisRoot).dartFiles)
          if (!p.isWithin(root, path)) path,
      };

  final Set<String> _files;
  final Set<String> _outsideFiles;
  final _packages = PackageResolver();
  final _contents = CachedMap<String, String?>(readSource);
  late final _directives = CachedMap<String, List<Directive>>(
    (path) => content(path)?.let(Directive.allIn).toList() ?? const [],
  );

  String? content(String path) => _contents[path];

  /// The directives in [path], none when it can't be read.
  List<Directive> directives(String path) => _directives[path];

  /// Whether nothing but inert directives is left in the file at [path].
  bool isEmptied(String path) => content(path)?.let(isDirectiveOnly) ?? false;

  /// The files outside the package with a directive that names [target],
  /// sorted.
  List<String> outsideFilesNaming(String target) => _outsideFiles
      .where(
        (path) => directives(path).any((d) => _link(d, path, target) != .none),
      )
      .sorted();

  /// The directives that name [target], by file, or `null` when one can't be
  /// dropped.
  Map<String, List<Directive>>? linksTo(String target) {
    final links = <String, List<Directive>>{};
    for (final path in _files) {
      if (path == target) {
        continue;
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
      if (links[path] case final named?
          when named.any((directive) => directive.isAnnotated) &&
              _endsAfter(named.last, path)) {
        return null;
      }
    }
    return links;
  }

  /// Whether nothing follows [directive] in [path] that its annotations could
  /// move to.
  bool _endsAfter(Directive directive, String path) {
    final source = content(path)!;
    return skipCommentsAndWhitespace(source, directive.end) == source.length;
  }

  _Link _link(Directive directive, String from, String target) {
    var link = _Link.none;
    for (final uri in directive.uris) {
      final resolved = _packages.resolve(uri.namedGroup('uri')!, from);
      if (resolved == null) {
        continue;
      }
      if (resolved == target) {
        link = .droppable;
      } else if (resolved == unknownPackage &&
          _libPathMatches(uri.namedGroup('uri')!, target)) {
        return .blocking;
      }
    }
    if (link == .none) {
      return link;
    }
    final losesAnnotations = directive.isAnnotated && !directive.isImport;
    return directive.isPartOf || directive.isConditional || losesAnnotations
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
    for (final Directive(:start, :end, :isAnnotated) in dropped.reversed) {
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
    File(path).writeAsStringSync(updated);
    _contents[path] = updated;
    _directives.invalidate(path);
  }

  void delete(String path) {
    File(path).deleteSync();
    _files.remove(path);
    _contents[path] = null;
    _directives[path] = const [];
  }
}

/// The spaces and tabs at the end of a text.
final _blankAtEnd = RegExp(r'[ \t]+$');
