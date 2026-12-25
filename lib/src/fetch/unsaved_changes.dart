/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Sends changed copies of files to the analysis server, and reads the errors
/// that the changes cause. The files on disk never change.
library;

import 'dart:io';

import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Range;

/// An error that the server published.
typedef _Error = ({Range range, String message});

/// Runs [lookup], restores every file that it changed, and returns what
/// [lookup] returns.
Future<T> withUnsavedChanges<T>(
  LspClient client,
  SourceIndex sources,
  Future<T> Function(UnsavedChanges changes) lookup,
) async {
  // The server analyzes a change about three times faster with the files
  // closed.
  final closed = client.closeAll();
  final changes = UnsavedChanges._(client, sources);
  final T result;
  try {
    result = await lookup(changes);
  } finally {
    changes.send(const {});
    for (final uri in closed) {
      client.ensureOpen(uri, sources.content(uri.toFilePath()));
    }
  }
  // Later stages read the outlines and errors of the restored files. After
  // an exception, this wait is skipped.
  await client.waitForChangesAnalyzed();
  return result;
}

/// The files whose content on the server differs from the files on disk.
final class UnsavedChanges {
  UnsavedChanges._(this._client, this._sources)
    : _errorsBefore = _publishedErrors(_client);

  final LspClient _client;
  final SourceIndex _sources;

  /// The errors in the files on disk, by path.
  final Map<String, Set<_Error>> _errorsBefore;

  /// The content on the server of each file that differs from the disk, by
  /// path. Only these files are restored, because sending a file starts a new
  /// analysis of everything that imports it.
  final _changed = <String, String>{};

  /// Sends [texts], the new content of files by path, to the server. A file
  /// that an earlier call changed and [texts] leaves out gets its content on
  /// disk back. A file whose content stays the same is not sent.
  void send(Map<String, String> texts) {
    for (final path in _changed.keys.toSet().difference(texts.keys.toSet())) {
      _send(path, _sources.content(path));
    }
    texts.forEach(_send);
  }

  void _send(String path, String text) {
    final onDisk = _sources.content(path);
    if (text == (_changed[path] ?? onDisk)) {
      return;
    }
    _client.didChange(File(path).uri, text);
    if (text == onDisk) {
      _changed.remove(path);
    } else {
      _changed[path] = text;
    }
  }

  /// Returns the ranges of the errors that the changes added, by path, once
  /// the server has analyzed them. Errors at declaration names are left out.
  ///
  /// [inOriginal] returns a range of a changed file in the content on disk. It
  /// is needed when the changes move text.
  Future<Map<String, Set<Range>>> newErrorRanges({
    Range Function(String path, Range range) inOriginal = _unmoved,
  }) async {
    await _client.waitForChangesAnalyzed();
    final newErrorsByPath = {
      for (final MapEntry(key: path, value: errors) in _publishedErrors(
        _client,
      ).entries)
        if ([
              for (final (:range, :message) in errors)
                if (!(_errorsBefore[path]?.contains((
                      range: inOriginal(path, range),
                      message: message,
                    )) ??
                    false))
                  range,
            ]
            case final added when added.isNotEmpty)
          path: added,
    };
    // An error can be in a file that isn't scanned, such as one that
    // `--exclude` skips. The file must be open to get an outline.
    for (final path in newErrorsByPath.keys) {
      _client.ensureOpen(File(path).uri, _sources.content(path));
    }
    final notAtNames = await Future.wait([
      for (final MapEntry(key: path, value: ranges) in newErrorsByPath.entries)
        _notAtDeclarationNames(path, ranges),
    ]);
    return {
      for (final (i, path) in newErrorsByPath.keys.indexed)
        // Two errors can have the same range.
        path: {for (final range in notAtNames[i]) inOriginal(path, range)},
    };
  }

  static Range _unmoved(String _, Range range) => range;

  /// Returns the [ranges] in [path] that aren't at a declaration's name. An
  /// error there comes from the declaration itself, such as a class that no
  /// longer implements its interface, so it isn't a use.
  Future<Iterable<Range>> _notAtDeclarationNames(
    String path,
    List<Range> ranges,
  ) async {
    final names = {
      for (final outline in (await _client.outline(File(path).uri)).descendants)
        ?outline.element.range,
    };
    return ranges.whereNot(names.contains);
  }
}

/// Returns the errors that the server has published, by path. Warnings and
/// hints are left out, because a use of a renamed declaration is always an
/// error.
Map<String, Set<_Error>> _publishedErrors(LspClient client) => {
  for (final MapEntry(key: uri, value: diagnostics)
      in client.diagnostics.entries)
    SourceIndex.pathOf(uri): {
      for (final diagnostic in diagnostics)
        if (diagnostic.severity == .error)
          (range: diagnostic.range, message: '${diagnostic.message}'),
    },
};
