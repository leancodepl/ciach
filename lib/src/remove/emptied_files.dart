import 'dart:io';

import 'package:ciach/src/model/removal_result.dart';
import 'package:ciach/src/remove/text_spans.dart';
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
/// `export`s, owns a `part`, or sits in a conditional import stays. So does
/// one that a file outside [rootPath] but under [analysisRootPath] names,
/// because `--remove` changes only the scanned package; `kept` lists it.
({List<DeletedFile> deleted, List<KeptFile> kept}) deleteEmptiedFiles(
  Set<String> paths,
  String rootPath, {
  String? analysisRootPath,
}) {
  if (paths.isEmpty) {
    return (deleted: const [], kept: const []);
  }
  final root = rootPath.absoluteNormalized;
  final analysisRoot = (analysisRootPath ?? rootPath).absoluteNormalized;
  final package = _Package(root, analysisRoot);
  final pending = paths.map(p.normalize).toSet();
  final deleted = <DeletedFile>[];
  final kept = <KeptFile>[];

  // Dropping a `part`/`export` line can empty that file in turn, and a deleted
  // file no longer keeps the files it names in a conditional import.
  var progressed = true;
  while (progressed) {
    progressed = false;
    for (final path in pending.sorted()) {
      final outside = package.isEmptied(path)
          ? package.outsideFilesNaming(path)
          : const <String>[];
      if (outside.isNotEmpty) {
        pending.remove(path);
        kept.add((
          filePath: relativePosix(path, root),
          namedIn: [
            for (final path in outside)
              relativeUsagePosix(path, root, analysisRoot),
          ],
        ));
      } else if (_deleteIfEmptied(package, path, pending, root)
          case final file?) {
        deleted.add(file);
        progressed = true;
      }
    }
  }
  return (deleted: deleted, kept: kept);
}

/// Deletes [path] if nothing but directives is left in it, dropping the
/// directives naming it and queueing their files in [pending].
DeletedFile? _deleteIfEmptied(
  _Package package,
  String path,
  Set<String> pending,
  String root,
) {
  if (package.content(path) == null) {
    pending.remove(path);
    return null;
  }
  if (!package.isEmptied(path)) {
    return null;
  }
  final links = package.linksTo(path);
  if (links == null) {
    return null;
  }
  for (final MapEntry(key: importer, value: spans) in links.entries) {
    package.dropSpans(importer, spans);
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

typedef _Span = ({int start, int end});

enum _Link { none, droppable, blocking }

/// The Dart files of the package at a root, contents cached across the
/// rewrites, and the ones outside it that the analysis root holds.
final class _Package {
  factory _Package(String root, String analysisRoot) {
    final files = scanPackageTree(
      analysisRoot,
    ).dartFiles.groupSetsBy((path) => p.isWithin(root, path));
    return ._(files[true] ?? {}, files[false] ?? const {});
  }

  _Package._(this._files, this._outsideFiles);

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
  List<String> outsideFilesNaming(String target) => [
    for (final path in _outsideFiles)
      // Only a file that may name it is parsed: stripping comments is slow.
      if ((content(path)?.contains(p.basename(target)) ?? false) &&
          directives(path).any((d) => _link(d, path, target) != .none))
        path,
  ]..sort();

  /// Spans to drop per file, or `null` when a directive naming [target] can't
  /// be dropped.
  Map<String, List<_Span>>? linksTo(String target) {
    final spans = <String, List<_Span>>{};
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
            final start = _startOf(directive);
            if (start == null) {
              return null;
            }
            spans.putIfAbsent(path, () => []).add((
              start: start,
              end: directive.end,
            ));
        }
      }
    }
    return spans;
  }

  /// Where to cut [directive]: an `export` goes with its annotations. Those of
  /// an `import` stay, because `@TestOn('vm')` above the first one applies to
  /// the whole file.
  static int? _startOf(Directive directive) =>
      directive.isImport ? directive.start : directive.startWithAnnotations;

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
    return directive.isPartOf || directive.isConditional ? .blocking : link;
  }

  /// Whether an unknown package's [uri] could still mean [target].
  static bool _libPathMatches(String uri, String target) {
    final libRelative = uri.substring(uri.indexOf('/') + 1);
    return p.posix.joinAll(p.split(target)).endsWith('/lib/$libRelative');
  }

  /// Drops [spans] from the file at [path]. They don't overlap, and they are in
  /// the order in which the file holds them. A line goes with its last
  /// directive.
  void dropSpans(String path, List<_Span> spans) {
    final source = content(path);
    if (source == null) {
      return;
    }
    var updated = '';
    var cursor = 0;
    for (final span in spans) {
      updated = '$updated${source.substring(cursor, span.start)}'.replaceFirst(
        _blankAtEnd,
        '',
      );
      cursor = span.end;
      if (updated.isEmpty || updated.endsWith('\n')) {
        cursor = consumeLineEnd(source, span.end);
        // Another directive follows on the same line.
        if (cursor == span.end) {
          cursor = skipSameLineBlank(source, cursor);
        }
      }
    }
    updated += source.substring(cursor);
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
