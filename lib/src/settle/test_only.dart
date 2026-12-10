/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/cross_library_refs.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/project_config/test_files.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/probed_references.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/transitive.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Finds the declarations that only tests use: declarations outside the test
/// files whose every use is in a test file (see [TestFiles]).
///
/// `@visibleForTesting` says that such uses are intended, so a declaration
/// that it marks is not reported. A type is reported once, without its
/// members.
final class TestOnlyDeclarations {
  TestOnlyDeclarations({
    required SourceIndex sources,
    required ReferenceClassifier classifier,
    required Verdict verdict,
  }) : _sources = sources,
       _classifier = classifier,
       _verdict = verdict;

  final SourceIndex _sources;
  final ReferenceClassifier _classifier;
  final Verdict _verdict;
  final _testFiles = TestFiles();

  /// Returns the findings for the [used] candidates, by index, that only
  /// tests use, sorted by location.
  ///
  /// A use is a reference in [refsByCandidate] outside [deadSpans], or a
  /// use that [crossLib] recovered. The uses of a candidate that
  /// [probedRefs] holds are only the ones in the files that name its type, so
  /// its full references are fetched before it is reported, and it is not
  /// reported when the server fails to find them.
  Future<List<UnusedDeclaration>> findings(
    List<Candidate> candidates,
    Iterable<int> used,
    List<List<Location>> refsByCandidate,
    DeadSpans deadSpans,
    CrossLibraryReferences crossLib,
    ProbedReferences probedRefs,
    String rootPath,
  ) async {
    Iterable<int> onlyTestsUse(List<List<Location>> refs) {
      final liveRefs = TransitiveSweep.liveRefs(refs, deadSpans);
      return used.where(
        (i) => _onlyTestsUse(candidates[i], liveRefs[i], crossLib),
      );
    }

    final fullRefs = await probedRefs.withFullReferencesOf(
      refsByCandidate,
      onlyTestsUse(refsByCandidate).toList(),
    );
    final testOnly = onlyTestsUse(
      fullRefs,
    ).map((i) => candidates[i]).whereNot(probedRefs.hasOnlyProbedUses).toList();
    final types = {
      for (final candidate in testOnly)
        if (candidate.isType) candidate.key,
    };
    return [
      for (final candidate in testOnly)
        if (!types.contains(candidate.containerKey))
          _verdict.finding(candidate, rootPath),
    ]..sort(compareByLocation);
  }

  /// The used candidates, by index, among [statuses] that are neither
  /// suppressed nor [reported]: the ones that [findings] checks.
  static List<int> usedUnreported(
    List<RefStatus> statuses,
    bool Function(int index) isSuppressed,
    Set<int> reported,
  ) => [
    for (final (i, status) in statuses.indexed)
      if (status == .used && !isSuppressed(i) && !reported.contains(i)) i,
  ];

  /// Whether [candidate] is outside the test files, `@visibleForTesting`
  /// doesn't mark it, and each of its uses among [refs] and the uses that
  /// [crossLib] recovered is in a test file. Doc comments don't count.
  bool _onlyTestsUse(
    Candidate candidate,
    List<Location> refs,
    CrossLibraryReferences crossLib,
  ) {
    if (candidate.isVisibleForTesting || _testFiles.contains(candidate.path)) {
      return false;
    }
    final paths = [
      for (final loc in _classifier.externalRefs(candidate, refs))
        if (!_sources.isDocReference(loc)) SourceIndex.pathOf(loc.uri),
      for (final usage in crossLib.recoveredUsages(candidate)) usage.path,
    ];
    return paths.isNotEmpty && paths.every(_testFiles.contains);
  }
}
