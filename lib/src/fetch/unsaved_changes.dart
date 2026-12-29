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
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// An error that the server published.
typedef _Error = ({Location location, String message});

/// Runs [lookups], and then opens the files that they closed again, because
/// the server answers requests about open files much faster. In a large app,
/// opening the files takes longer than a lookup, so lookups that follow each
/// other should share one call.
Future<T> withUnsavedChanges<T>(
  LspClient client,
  SourceIndex sources,
  Future<T> Function(UnsavedChanges changes) lookups,
) async {
  final changes = UnsavedChanges._(client, sources);
  final T result;
  try {
    result = await lookups(changes);
  } finally {
    changes._reopenFiles();
  }
  // Later stages read the outlines and errors of the restored files. After
  // an exception, this wait is skipped.
  await client.waitForChangesAnalyzed();
  return result;
}

/// The files whose content on the server differs from the files on disk.
final class UnsavedChanges {
  UnsavedChanges._(this._client, this._sources);

  final LspClient _client;
  final SourceIndex _sources;

  /// The files that [during] closed.
  final _closed = <Uri>{};

  /// The errors in the files on disk.
  Set<_Error> _errorsBefore = const {};

  /// The content on the server of each file that differs from the disk, by
  /// path. Only these files are restored, because sending a file starts a new
  /// analysis of everything that imports it.
  final _changed = <String, String>{};

  /// Runs [lookup], restores every file that it changed, and returns what
  /// [lookup] returns.
  Future<T> during<T>(Future<T> Function() lookup) async {
    // The server analyzes a change about three times faster with the files
    // closed.
    _closed.addAll(_client.closeAll());
    _errorsBefore = _publishedErrors(_client);
    final T result;
    try {
      result = await lookup();
    } finally {
      send(const {});
    }
    await _client.waitForChangesAnalyzed();
    return result;
  }

  void _reopenFiles() {
    for (final uri in _closed) {
      _client.ensureOpen(uri, _sources.content(uri.toFilePath()));
    }
  }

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

  /// Returns the locations of the errors that the changes added, once the
  /// server has analyzed them. Errors at declaration names are left out.
  ///
  /// [inOriginal] returns a location in a changed file in the content on disk.
  /// It is needed when the changes move text.
  Future<Set<Location>> newErrors({
    Location Function(Location location) inOriginal = _unmoved,
  }) async {
    await _client.waitForChangesAnalyzed();
    final added = [
      for (final (:location, :message) in _publishedErrors(_client))
        if (!_errorsBefore.contains((
          location: inOriginal(location),
          message: message,
        )))
          location,
    ].groupListsBy((location) => SourceIndex.pathOf(location.uri));
    // An error can be in a file that isn't scanned, such as one that
    // `--exclude` skips. The file must be open to get an outline.
    for (final path in added.keys) {
      _client.ensureOpen(File(path).uri, _sources.content(path));
    }
    final notAtNames = await Future.wait([
      for (final MapEntry(key: path, value: inFile) in added.entries)
        _notAtDeclarationNames(path, inFile),
    ]);
    // Two errors can have the same location.
    return notAtNames.flattened.map(inOriginal).toSet();
  }

  static Location _unmoved(Location location) => location;

  /// Returns the [errors] in [path] that aren't at a declaration's name. An
  /// error there comes from the declaration itself, such as a class that no
  /// longer implements its interface, so it isn't a use.
  Future<Iterable<Location>> _notAtDeclarationNames(
    String path,
    List<Location> errors,
  ) async {
    final names = {
      for (final outline in (await _client.outline(File(path).uri)).descendants)
        ?outline.element.range,
    };
    return errors.whereNot((error) => names.contains(error.range));
  }
}

/// Returns the errors that the server has published. Warnings and hints are
/// left out, because a use of a renamed declaration is always an error.
Set<_Error> _publishedErrors(LspClient client) => {
  for (final MapEntry(key: uri, value: diagnostics)
      in client.diagnostics.entries)
    for (final diagnostic in diagnostics)
      if (diagnostic.severity == .error)
        (
          location: .new(
            uri: File(SourceIndex.pathOf(uri)).uri.toString(),
            range: diagnostic.range,
          ),
          message: '${diagnostic.message}',
        ),
};
