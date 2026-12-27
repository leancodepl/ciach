/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidate_collector.dart';
import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/declaration_scanner.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;

final _log = Logger('ciach.finder');

/// The markers of each file, by its absolute path, with the names that each
/// marker keeps.
typedef KeptByMarkers = Map<String, Map<MarkerAt, List<MarkedName>>>;

/// Finds the `// ciach:` markers without which ciach would report nothing.
///
/// Another scan, which reads no markers, tells what ciach would report, also
/// with other options, such as `--also tojson`. It leaves out all markers at
/// once, because two marked declarations that only use each other both need
/// theirs.
///
/// A marker that keeps something that no code refers to is needed, which one
/// request tells. The other scan runs only when that leaves some markers.
final class UnneededMarkers {
  UnneededMarkers({
    required DeclarationScanner scanner,
    required FinderOptions options,
    required SourceIndex sources,
  }) : _scanner = scanner,
       _options = .reportingMore(options),
       _sources = .withoutMarkers(sources),
       _markedSources = sources;

  final DeclarationScanner _scanner;
  final FinderOptions _options;

  /// The files, read as if they had no markers.
  final SourceIndex _sources;
  final SourceIndex _markedSources;

  /// Returns a warning for each marker of [keptByMarkers], and for the
  /// `// ciach:ignore-file` marker of each of [ignoredFiles], that is not
  /// needed.
  Future<List<String>> warnings(
    KeptByMarkers keptByMarkers, {
    required List<String> ignoredFiles,
  }) async {
    if (keptByMarkers.isEmpty && ignoredFiles.isEmpty) {
      return const [];
    }
    _log.info('Checking which `// $ignoreMarker` markers are needed…');
    final markers = await _withoutUnreferenced(keptByMarkers);
    final files = await _filesWithoutUnreferenced(ignoredFiles);
    if (markers.isEmpty && files.isEmpty) {
      return const [];
    }
    final unmarked = await _scanner.scan(
      _options,
      _sources,
      ignoredFiles: files,
    );
    return [
      ..._unneededMarkers(markers, unmarked),
      ..._unneededFileMarkers(files, unmarked),
    ].sorted(compareNatural);
  }

  /// Returns the markers of [keptByMarkers] that keep only names that code can
  /// use.
  Future<KeptByMarkers> _withoutUnreferenced(
    KeptByMarkers keptByMarkers,
  ) async => {
    for (final MapEntry(key: path, value: markers) in keptByMarkers.entries)
      path: {
        for (final MapEntry(key: marker, value: names) in markers.entries)
          if (!await _hasUnreferenced(path, [
            for (final name in names)
              if (!name.hasUnnamedUses) name.position,
          ]))
            marker: names,
      },
  }..removeWhere((_, markers) => markers.isEmpty);

  /// Returns the files of [ignoredFiles] with only declarations that code can
  /// use, or none when the options leave some declarations out.
  Future<List<String>> _filesWithoutUnreferenced(
    List<String> ignoredFiles,
  ) async {
    if (!_options.includePublic ||
        !_options.kinds.containsAll(FinderOptions.defaultKinds)) {
      return const [];
    }
    final collector = _scanner.collector(_options, _sources);
    return [
      for (final path in ignoredFiles)
        if (await collector.collect(path) case final declarations
            when declarations.isNotEmpty &&
                !await _hasUnreferenced(path, [
                  for (final declaration in declarations)
                    if (!declaration.hasUnnamedUses)
                      declaration.namePosition.name,
                ]))
          path,
    ];
  }

  /// Returns whether no code refers to one of [names] in the file at [path].
  /// Stops at the first batch of requests that finds one.
  Future<bool> _hasUnreferenced(String path, List<Position> names) async {
    for (final batch in names.slices(_options.concurrency)) {
      final areReferenced = await Future.wait([
        for (final name in batch) _scanner.isReferenced(path, name),
      ]);
      if (areReferenced.contains(false)) {
        return true;
      }
    }
    return false;
  }

  /// Returns a warning for each marker of [keptByMarkers] that keeps only
  /// declarations and parameters that [unmarked], a scan that reads no markers,
  /// doesn't report.
  ///
  /// A marker that keeps something which that scan doesn't check, such as an
  /// override, gets no warning: other options may report it.
  List<String> _unneededMarkers(
    KeptByMarkers keptByMarkers,
    DeclarationScan unmarked,
  ) {
    final rootPath = _options.rootPath;
    final parameters = unmarked.parameters;
    final parameterOwners = unmarked.parameterOwners;
    final reported = DeadSpans.of(
      _findingsOf(unmarked),
      rootPath,
      withReportOnly: true,
    );
    final checkedAt = {
      for (final candidate in unmarked.checked)
        candidate.namePosition: candidate,
    };
    final ownersByPath = parameterOwners.groupListsBy((owner) => owner.path);
    final parametersByPath = parameters.groupListsBy(
      (parameter) => absoluteUnder(parameter.filePath, rootPath),
    );

    /// Whether the parameters of [function] were checked and none is reported.
    bool hasOnlyUsedParameters(Candidate function) =>
        parameterOwners.contains(function) &&
        !(parametersByPath[function.path]?.any(
              (parameter) => function.outline.range.contains(
                parameter.range.toRange.start,
              ),
            ) ??
            false);

    bool isUnneeded(String path, MarkedName name) {
      final (:position, :isParameter, hasUnnamedUses: _) = name;
      if (reported.covers(path, position)) {
        return false;
      }
      if (isParameter) {
        return ownersByPath[path]?.any(
              (owner) => owner.outline.range.contains(position),
            ) ??
            false;
      }
      final declaration = checkedAt[(path: path, name: position)];
      // A marker at a function also keeps its parameters.
      return declaration != null &&
          (!declaration.declaresReportableParameters ||
              hasOnlyUsedParameters(declaration));
    }

    return [
      for (final MapEntry(key: path, value: markers) in keptByMarkers.entries)
        for (final MapEntry(key: marker, value: names) in markers.entries)
          if (names.every((name) => isUnneeded(path, name)))
            _warning(relativePosix(path, rootPath), marker),
    ];
  }

  /// Returns a warning for the marker of each of [ignoredFiles] in which
  /// [unmarked], a scan that reads no markers, reports nothing.
  List<String> _unneededFileMarkers(
    List<String> ignoredFiles,
    DeclarationScan unmarked,
  ) {
    final reportedFiles = {
      for (final finding in _findingsOf(unmarked)) finding.filePath,
    };
    final checkedFiles = {
      for (final declaration in unmarked.checked) declaration.path,
    };
    return [
      for (final path in ignoredFiles)
        if (relativePosix(path, _options.rootPath) case final file
            when checkedFiles.contains(path) && !reportedFiles.contains(file))
          _warning(file, (
            line: _markedSources.ignoreMarkers(path).fileMarkerLine!,
            marker: ignoreFileMarker,
          )),
    ];
  }
}

String _warning(String file, MarkerAt marker) =>
    '$file:${marker.line + 1}: `// ${marker.marker}` is not needed: ciach reports nothing without it.';

List<UnusedDeclaration> _findingsOf(DeclarationScan scan) => [
  ...scan.settled.unused,
  ...scan.settled.docOnly,
  ...scan.settled.testOnly,
  for (final (:finding, setters: _) in scan.settled.neverRead) finding,
  ...scan.parameters,
];
