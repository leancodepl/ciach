/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Finds the uses of `call` methods that the reference search misses: an
/// object invoked like a function (`obj(1)`) and an object used where a
/// function is expected (`int Function(int) f = obj`).
///
/// The analysis server keeps no index entry for these implicit uses, but it
/// still reports a compile error at each of them once the method is gone. So
/// the `call` methods are renamed in unsaved copies of their files, together
/// with the methods that they override and that override them, and every new
/// error marks a possible use. Each of those expressions is then rewritten to
/// name the method, as in `obj.renamed(1)`, and a definition lookup on that
/// name says which method the use selects.
///
/// An error can hide another use: `obj(1)` has no type while it is an error, so
/// the second use in `obj(1)(2)` causes no error of its own. The rewritten use
/// has its type back, so the errors are read again until no new use appears.
/// The files on disk never change.
library;

import 'dart:math';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/override_hierarchies.dart';
import 'package:ciach/src/fetch/unsaved_changes.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/source/line_starts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:collection/collection.dart';
import 'package:petitparser/petitparser.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position, Range;

final _log = Logger('ciach.implicit_calls');

/// The name that replaces `call` while the uses are looked up. It has the
/// length of `call`, so every position after it stays the same.
const _renamed = r'ca$l';

const _lookupFailed =
    'Could not look up the implicit uses of `call` methods; kept them all.';

/// Returns the uses of each of [calls] that the reference search misses, or
/// `null` when a request fails. [referencesTo] returns the ones that the search
/// finds for the name at a position.
///
/// A use counts for every method in the same override hierarchy. A method is
/// left out when its hierarchy reaches outside [analysisRoot], because the uses
/// there can't be found. Every method is left out when an error remains that
/// may be a use of any of them.
Future<Map<Candidate, List<Location>>?> findImplicitCalls({
  required LspClient client,
  required SourceIndex sources,
  required List<Candidate> calls,
  required Future<List<Location>> Function(Uri uri, Position name) referencesTo,
  required String analysisRoot,
  required int concurrency,
}) async {
  if (calls.isEmpty) {
    return const {};
  }
  _log.info(
    'Looking up the implicit uses of ${plural(calls.length, '`call` method', '`call` methods')}…',
  );
  try {
    final hierarchies = await overrideHierarchies(
      client,
      calls,
      analysisRoot: analysisRoot,
      concurrency: concurrency,
    );
    if (hierarchies.isEmpty) {
      return const {};
    }
    final references = await mapPooled(
      hierarchies,
      concurrency,
      (hierarchy) => hierarchy.references(referencesTo),
    );
    final renamedContentOf = _renamedContent(sources, {
      for (final hierarchy in hierarchies) ...hierarchy.members,
      ...references.flattened,
    });
    final hierarchiesOf = await withUnsavedChanges(
      client,
      sources,
      (changes) => _ImplicitUses(
        client,
        sources,
        changes,
        hierarchies: hierarchies,
        renamedContentOf: renamedContentOf,
        concurrency: concurrency,
      ).find(),
    );
    return {
      if (hierarchiesOf != null)
        for (final hierarchy in hierarchies)
          for (final call in hierarchy.candidates)
            call: [
              for (final MapEntry(key: use, value: used)
                  in hierarchiesOf.entries)
                if (used.contains(hierarchy)) use,
            ],
    };
  } on LspRequestException catch (e) {
    recordProblem(_lookupFailed, e, path: calls.first.path);
    return null;
  }
}

/// Returns the content of the files with [names], by path, with each `call`
/// there replaced by [_renamed].
Map<String, String> _renamedContent(
  SourceIndex sources,
  Set<Location> names,
) => {
  for (final MapEntry(key: path, value: inFile)
      in names.groupListsBy((name) => SourceIndex.pathOf(name.uri)).entries)
    path: sources.contentWith(path, [
      for (final name in inFile)
        if (sources.textOf(path, name.range) == 'call')
          (offset: sources.offsetOf(path, name.range.start)!, text: _renamed),
    ]),
};

/// The implicit uses of the `call` methods in some hierarchies.
final class _ImplicitUses {
  _ImplicitUses(
    this._client,
    this._sources,
    this._changes, {
    required List<OverrideHierarchy> hierarchies,
    required Map<String, String> renamedContentOf,
    required int concurrency,
  }) : _hierarchies = hierarchies,
       _renamedContentOf = renamedContentOf,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final UnsavedChanges _changes;
  final List<OverrideHierarchy> _hierarchies;
  final Map<String, String> _renamedContentOf;
  final int _concurrency;

  /// Returns the hierarchies of the methods that each use selects, or `null`
  /// when an error remains that may be a use of any method.
  Future<Map<Location, Set<OverrideHierarchy>>?> find() async {
    final found = <Location, Set<OverrideHierarchy>>{};
    while (true) {
      final errors = await _errorsBeyond(found.keys.toSet());
      if (errors.isEmpty) {
        return found;
      }
      final selected = await _selectedBy(errors, found.keys);
      if (selected.isEmpty) {
        _log.fine(
          'Kept every `call` method, because these errors may be uses: '
          '${errors.map((e) => '${e.uri}:${e.range.start.line + 1}').join(', ')}',
        );
        return null;
      }
      // An error that selects no method can come from another one that does, so
      // it counts only when it is still there after that one is rewritten.
      found.addAll(selected);
    }
  }

  /// Returns the new errors that remain once [uses] are rewritten.
  Future<Set<Location>> _errorsBeyond(Set<Location> uses) async {
    final files = _send(uses);
    final errors = await _changes.newErrors(
      inOriginal: (location) => _inOriginal(location, files),
    );
    return errors
        // An empty range is at a name that a rewritten use inserts.
        .whereNot((error) => error.range.start == error.range.end)
        .toSet()
        .difference(uses);
  }

  /// Returns the hierarchies of the methods that each of [errors] selects when
  /// it is rewritten along with [uses]. An error that selects none is left out.
  Future<Map<Location, Set<OverrideHierarchy>>> _selectedBy(
    Set<Location> errors,
    Iterable<Location> uses,
  ) async {
    final files = _send({...uses, ...errors});
    final rewritten = [
      for (final file in files.values)
        ...file.uses.where((use) => errors.contains(use.original)),
    ];
    final hierarchies = await mapPooled(rewritten, _concurrency, (use) async {
      final methods = [
        for (final method in await _client.definition(
          .parse(use.original.uri),
          use.name,
        ))
          _inOriginal(method, files),
      ];
      return _hierarchies
          .where((hierarchy) => methods.any(hierarchy.hasNameAt))
          .toSet();
    });
    return {
      for (final (i, use) in rewritten.indexed)
        if (hierarchies[i].isNotEmpty) use.original: hierarchies[i],
    };
  }

  /// Sends the renamed files with [uses] rewritten, and returns the files.
  Map<String, _RewrittenFile> _send(Set<Location> uses) {
    final usesByPath = uses.groupListsBy((use) => SourceIndex.pathOf(use.uri));
    final files = {
      for (final path in {..._renamedContentOf.keys, ...usesByPath.keys})
        path: _RewrittenFile.of(
          _sources,
          path,
          _renamedContentOf[path] ?? _sources.content(path),
          usesByPath[path] ?? const [],
        ),
    };
    _changes.send(files.map((path, file) => .new(path, file.text)));
    return files;
  }

  /// [location] in the unchanged content of its file, when the file is one of
  /// [files].
  Location _inOriginal(Location location, Map<String, _RewrittenFile> files) =>
      files[SourceIndex.pathOf(location.uri)]?.let(
        (file) => .new(
          uri: location.uri,
          range: file.inOriginal(location.range, _sources),
        ),
      ) ??
      location;
}

/// The content of a file with its uses of `call` methods rewritten to name the
/// method, as in `obj.renamed(1)` or `(a ?? b).renamed`.
final class _RewrittenFile {
  _RewrittenFile._(
    this.path,
    this.text,
    this.uses,
    this._insertions,
    this._lineStarts,
  );

  /// Rewrites each of [uses] in [content], which has the same positions as the
  /// content of [path] on disk.
  factory _RewrittenFile.of(
    SourceIndex sources,
    String path,
    String content,
    List<Location> uses,
  ) {
    // The text before and after each use, applied from the start. At one
    // offset, the uses that end there close before others open, and the use
    // whose other end is further away goes on the outside: an inner use closes
    // first, and an outer use opens first.
    final insertions =
        [
          for (final use in uses)
            if (sources.offsetsOf(path, use.range) case (
              :final start,
              :final end,
            ))
              // An invoked expression needs no parentheses, and in the cascade
              // `a..b(1)` they would be a syntax error.
              if (content.startsWith(_argumentsStart, end))
                (offset: end, otherEnd: start, text: '.$_renamed', use: use)
              else ...[
                (offset: start, otherEnd: end, text: '(', use: null),
                (offset: end, otherEnd: start, text: ').$_renamed', use: use),
              ],
        ].sorted(
          (a, b) => switch ((
            a.offset.compareTo(b.offset),
            a.use != null,
            b.use != null,
          )) {
            (0, true, false) => -1,
            (0, false, true) => 1,
            (0, _, _) => b.otherEnd.compareTo(a.otherEnd),
            (final order, _, _) => order,
          },
        );
    final text = StringBuffer();
    final nameOffsets = <({Location use, int offset})>[];
    final inserted = <({int offset, int length})>[];
    var copied = 0;
    for (final (:offset, text: insertion, :use, otherEnd: _) in insertions) {
      text.write(content.substring(copied, offset));
      copied = offset;
      inserted.add((offset: text.length, length: insertion.length));
      text.write(insertion);
      if (use != null) {
        nameOffsets.add((use: use, offset: text.length - _renamed.length));
      }
    }
    text.write(content.substring(copied));
    final rewritten = text.toString();
    final lineStarts = lineStartsOf(rewritten);
    return ._(
      path,
      rewritten,
      [
        for (final (:use, :offset) in nameOffsets)
          (original: use, name: positionIn(lineStarts, offset)),
      ],
      inserted,
      lineStarts,
    );
  }

  /// The start of the arguments or type arguments of an invocation. When a `<`
  /// starts no type arguments, the use is left without a method, and then every
  /// `call` method is kept.
  static final _argumentsStart = anyOf('(<').toPattern();

  final String path;

  /// The content with every use rewritten.
  final String text;

  /// The uses: where each one is in the content on disk, and the position of
  /// the method name that [text] adds to it.
  final List<({Location original, Position name})> uses;

  /// Where [text] has inserted characters, in order.
  final List<({int offset, int length})> _insertions;

  /// The offset at which each line of [text] starts.
  final List<int> _lineStarts;

  /// Returns [range], which is in [text], in the content on disk. A position
  /// inside inserted characters becomes the one where they are inserted.
  Range inOriginal(Range range, SourceIndex sources) {
    Position original(Position position) {
      final offset = _lineStarts[position.line] + position.character;
      final shift = _insertions
          .takeWhile((insertion) => insertion.offset < offset)
          .map((insertion) => min(insertion.length, offset - insertion.offset))
          .sum;
      return sources.positionOf(path, offset - shift);
    }

    return .new(start: original(range.start), end: original(range.end));
  }
}
