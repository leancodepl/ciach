/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidate_collector.dart';
import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/project_config/test_files.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/declaration_scanner.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';

final _log = Logger('ciach.finder');

/// The markers of each file, by its absolute path, with the names that each
/// marker keeps.
typedef KeptByMarkers = Map<String, Map<MarkerAt, List<MarkedName>>>;

/// Finds the `// ciach:` markers without which ciach would report nothing, also
/// with other options, such as `--also tojson`.
///
/// It compares the markers with a scan that reads none of them. That scan
/// leaves out all markers at once, because two marked declarations that only
/// use each other both need theirs.
final class UnneededMarkers {
  UnneededMarkers({
    required DeclarationScanner scanner,
    required FinderOptions options,
    required SourceIndex sources,
  }) : _scanner = scanner,
       _options = _reportingMore(options),
       _sources = .withoutMarkers(sources),
       _markedSources = sources;

  final DeclarationScanner _scanner;
  final FinderOptions _options;

  /// The files, read as if they had no markers.
  final SourceIndex _sources;
  final SourceIndex _markedSources;

  late final _classifier = ReferenceClassifier(
    _sources,
    unusedUnionMembers: _options.unusedUnionMembers,
  );
  final _testFiles = TestFiles();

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
    // One request often shows that a marker is needed, which saves the scan.
    final markers = await _withoutUnused(keptByMarkers);
    if (markers.isEmpty && await _filesWithoutUnused(ignoredFiles).isEmpty) {
      return const [];
    }
    // The scan runs in any case now, so it starts while the server answers
    // about the rest of the files.
    final files = _filesWithoutUnused(ignoredFiles).toList();
    final unmarked = await _scanner.scan(
      _options,
      _sources,
      ignoredFiles: files,
    );
    final reported = DeadSpans.of(
      _findingsOf(unmarked),
      _options.rootPath,
      withReportOnly: true,
    );
    return [
      ..._unneededMarkers(markers, unmarked, reported),
      ..._unneededFileMarkers(await files, unmarked, reported),
    ].sorted(compareNatural);
  }

  /// Returns the markers of [keptByMarkers], without those that keep a name
  /// that is surely unused.
  Future<KeptByMarkers> _withoutUnused(KeptByMarkers keptByMarkers) async {
    final entries = [
      for (final MapEntry(key: path, value: markers) in keptByMarkers.entries)
        for (final MapEntry(key: marker, value: names) in markers.entries)
          (path: path, marker: marker, names: names),
    ];
    final hasUnused = await mapPooled(
      entries,
      _options.concurrency,
      (entry) => _hasUnused(entry.path, entry.names),
    );
    final unsettled = <String, Map<MarkerAt, List<MarkedName>>>{};
    for (final (i, (:path, :marker, :names)) in entries.indexed) {
      if (!hasUnused[i]) {
        (unsettled[path] ??= {})[marker] = names;
      }
    }
    return unsettled;
  }

  /// Returns the files of [ignoredFiles] that ciach checks, without those that
  /// have a surely unused declaration. Returns none when the options leave some
  /// declarations out.
  Stream<String> _filesWithoutUnused(List<String> ignoredFiles) async* {
    if (!_options.includePublic ||
        !_options.kinds.containsAll(FinderOptions.defaultKinds)) {
      return;
    }
    final collector = _scanner.collector(_options, _sources);
    for (final path in ignoredFiles) {
      final declarations = await collector.collect(path);
      if (declarations.isNotEmpty &&
          !await _hasUnusedDeclaration(path, declarations)) {
        yield path;
      }
    }
  }

  /// Returns whether one of [declarations] in the file at [path] is surely
  /// unused. An unused type settles that without a request for each member.
  Future<bool> _hasUnusedDeclaration(
    String path,
    List<Candidate> declarations,
  ) async {
    bool isMember(Candidate declaration) => declaration.parent != null;
    for (final group in [
      declarations.whereNot(isMember),
      declarations.where(isMember),
    ]) {
      if (await _hasUnused(path, [
        for (final declaration in group)
          (position: declaration.namePosition.name, declaration: declaration),
      ])) {
        return true;
      }
    }
    return false;
  }

  /// Returns whether one of [names] in the file at [path] is surely unused.
  /// Stops at the first batch of requests that finds one.
  Future<bool> _hasUnused(String path, List<MarkedName> names) async {
    for (final batch in names.slices(_options.concurrency)) {
      final canBeUsed = await Future.wait([
        for (final name in batch) _canBeUsed(path, name),
      ]);
      if (canBeUsed.contains(false)) {
        return true;
      }
    }
    return false;
  }

  /// Returns `false` when ciach would report [name] in the file at [path],
  /// because nothing uses it, or only tests or doc comments do.
  Future<bool> _canBeUsed(String path, MarkedName name) async {
    final (:position, :declaration) = name;
    if (declaration?.hasUnnamedUses ?? false) {
      return true;
    }
    final references = await _scanner.referencesTo(path, position);
    if (references == null || declaration == null) {
      return references?.isNotEmpty ?? true;
    }
    final testUsesCount =
        declaration.isVisibleForTesting || _testFiles.contains(path);
    return _classifier
        .usesOf(declaration, references, .empty)
        .any((use) => testUsesCount || !_testFiles.contains(use.path));
  }

  /// Returns a warning for each marker of [keptByMarkers] that keeps only
  /// declarations and parameters that [unmarked], a scan that reads no markers,
  /// doesn't report. [reported] are the spans of its findings.
  ///
  /// A marker that keeps something which that scan doesn't check, such as an
  /// override, gets no warning: other options may report it.
  List<String> _unneededMarkers(
    KeptByMarkers keptByMarkers,
    DeclarationScan unmarked,
    DeadSpans reported,
  ) {
    final rootPath = _options.rootPath;
    final checkedAt = {
      for (final candidate in unmarked.checked)
        candidate.namePosition: candidate,
    };
    final ownersByPath = unmarked.parameterOwners.groupListsBy(
      (owner) => owner.path,
    );
    final parametersByPath = unmarked.parameters.groupListsBy(
      (parameter) => absoluteUnder(parameter.filePath, rootPath),
    );

    /// Whether the parameters of [function] were checked and none is reported.
    bool hasOnlyUsedParameters(Candidate function) =>
        unmarked.parameterOwners.contains(function) &&
        !(parametersByPath[function.path]?.any(
              (parameter) => function.outline.range.contains(
                parameter.range.toRange.start,
              ),
            ) ??
            false);

    bool isUnneeded(String path, MarkedName name) {
      final (:position, declaration: marked) = name;
      if (reported.covers(path, position)) {
        return false;
      }
      if (marked == null) {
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
  /// [unmarked], a scan that reads no markers, checks something but reports and
  /// removes nothing. [reported] are the spans of its findings.
  List<String> _unneededFileMarkers(
    List<String> ignoredFiles,
    DeclarationScan unmarked,
    DeadSpans reported,
  ) {
    final checkedFiles = {
      for (final declaration in unmarked.checked) declaration.path,
    };
    return [
      for (final path in ignoredFiles)
        if (checkedFiles.contains(path) && !reported.areIn(path))
          _warning(relativePosix(path, _options.rootPath), (
            line: _markedSources.ignoreMarkers(path).fileMarkerLine!,
            marker: ignoreFileMarker,
          )),
    ];
  }
}

/// Returns [options] with the settings on that make ciach report more:
/// [FinderOptions.transitive], [FinderOptions.reportToJson] and
/// [FinderOptions.unusedUnionMembers].
FinderOptions _reportingMore(FinderOptions options) => .new(
  rootPath: options.rootPath,
  analysisRootPath: options.analysisRootPath,
  globRootPath: options.globRootPath,
  includeGlobs: options.includeGlobs,
  excludeGlobs: options.excludeGlobs,
  kinds: options.kinds,
  includePublic: options.includePublic,
  exportedPackages: options.exportedPackages,
  includeGenerated: options.includeGenerated,
  additionalGeneratedGlobs: options.additionalGeneratedGlobs,
  skipOverrides: options.skipOverrides,
  unusedUnionMembers: true,
  reportToJson: true,
  entryPoints: options.entryPoints,
  translations: options.translations,
  concurrency: options.concurrency,
  dartExecutable: options.dartExecutable,
);

String _warning(String file, MarkerAt marker) =>
    '$file:${marker.line + 1}: `// ${marker.marker}` is not needed: ciach reports nothing without it.';

List<UnusedDeclaration> _findingsOf(DeclarationScan scan) => [
  ...scan.settled.unused,
  ...scan.settled.docOnly,
  ...scan.settled.testOnly,
  for (final (:finding, setters: _) in scan.settled.neverRead) finding,
  ...scan.parameters,
];
