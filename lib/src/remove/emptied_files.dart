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
/// `export`s, owns a `part`, or sits in a conditional import stays.
List<DeletedFile> deleteEmptiedFiles(Set<String> paths, String rootPath) {
  if (paths.isEmpty) {
    return const [];
  }
  final root = rootPath.absoluteNormalized;
  final package = _Package(root);
  final pending = paths.map(p.normalize).toSet();
  final deleted = <DeletedFile>[];

  // Dropping a `part`/`export` line can empty that file in turn, and a deleted
  // file no longer keeps the files it names in a conditional import.
  var progressed = true;
  while (progressed) {
    progressed = false;
    for (final path in pending.sorted()) {
      if (_deleteIfEmptied(package, path, pending, root) case final file?) {
        deleted.add(file);
        progressed = true;
      }
    }
  }
  return deleted;
}

/// Deletes [path] if nothing but directives is left in it, dropping the
/// directives naming it and queueing their files in [pending].
DeletedFile? _deleteIfEmptied(
  _Package package,
  String path,
  Set<String> pending,
  String root,
) {
  final content = package.content(path);
  if (content == null) {
    pending.remove(path);
    return null;
  }
  if (!isDirectiveOnly(content)) {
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

/// The package's Dart files, contents cached across the rewrites.
final class _Package {
  _Package(String root) : _files = scanPackageTree(root).dartFiles;

  final Set<String> _files;
  final _packages = PackageResolver();
  final _contents = CachedMap<String, String?>(readSource);
  late final _directives = CachedMap<String, List<Directive>>(
    (path) => content(path)?.let(Directive.allIn).toList() ?? const [],
  );

  String? content(String path) => _contents[path];

  /// The directives in [path], none when it can't be read.
  List<Directive> directives(String path) => _directives[path];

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
            spans.putIfAbsent(path, () => []).add((
              start: directive.start,
              end: directive.end,
            ));
        }
      }
    }
    return spans;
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
