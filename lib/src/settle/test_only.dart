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
import 'package:ciach/src/util/reachability.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Finds the declarations that only tests use: declarations outside the test
/// files that tests reach and that no code outside the tests reaches (see
/// [TestFiles]). With `transitive`, a declaration reaches what it uses, so a
/// private helper of a test-only method is test-only too; without it, only
/// the declarations that tests use directly are found.
///
/// `@visibleForTesting` says that such uses are intended, so a declaration
/// that it marks is not reported, and what it uses is not either. A type is
/// reported once, without its members.
final class TestOnlyDeclarations {
  TestOnlyDeclarations({
    required ReferenceClassifier classifier,
    required Verdict verdict,
    required bool transitive,
  }) : _classifier = classifier,
       _verdict = verdict,
       _transitive = transitive;

  final ReferenceClassifier _classifier;
  final Verdict _verdict;
  final bool _transitive;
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
    List<int> used,
    List<List<Location>> refsByCandidate,
    DeadSpans deadSpans,
    CrossLibraryReferences crossLib,
    ProbedReferences probedRefs,
    String rootPath,
  ) async {
    var refs = refsByCandidate;
    // The full references of a probed candidate can show a use outside the
    // tests, which reaches more, so the check runs again until it finds no
    // probed candidate. Each candidate's references are fetched once.
    while (true) {
      final liveRefs = TransitiveSweep.liveRefs(refs, deadSpans);
      final testOnly = _testOnly(
        candidates,
        used,
        liveRefs,
        crossLib,
        probedRefs,
        rootPath,
      );
      final fullRefs = await probedRefs.withFullReferencesOf(refs, testOnly);
      if (identical(fullRefs, refs)) {
        return _report(candidates, testOnly, liveRefs, crossLib, rootPath);
      }
      refs = fullRefs;
    }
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

  /// Returns the [used] candidates, by index, that tests reach and no code
  /// outside the tests reaches, from the uses among [liveRefs] and those that
  /// [crossLib] recovered.
  ///
  /// The candidates that can't be test-only count as code outside the tests.
  /// So do all candidates without `transitive`, so that only a use from a
  /// test file makes a candidate test-only.
  Set<int> _testOnly(
    List<Candidate> candidates,
    List<int> used,
    List<List<Location>> liveRefs,
    CrossLibraryReferences crossLib,
    ProbedReferences probedRefs,
    String rootPath,
  ) {
    final candidateOf = {
      for (final i in used)
        if (_canBeTestOnly(candidates[i], probedRefs))
          _verdict.finding(candidates[i], rootPath): i,
    };
    final spans = _transitive
        ? DeadSpans.of(candidateOf.keys, rootPath)
        : DeadSpans.empty;
    final fromTests = <Use>[];
    final fromOtherCode = <Use>[];
    for (final i in candidateOf.values) {
      for (final (:path, :position) in _classifier.usesOf(
        candidates[i],
        liveRefs[i],
        crossLib,
      )) {
        if (_testFiles.contains(path)) {
          fromTests.add((target: i, containers: const []));
        } else {
          fromOtherCode.add((
            target: i,
            containers: [
              for (final owner in spans.ownersOf(path, position))
                candidateOf[owner]!,
            ],
          ));
        }
      }
    }
    final indices = candidateOf.values.toSet();
    final reachedOnlyFromTests = unreached(indices, [
      ...fromTests,
      ...fromOtherCode.where((use) => use.containers.isNotEmpty),
    ]);
    return unreached(indices, fromOtherCode).difference(reachedOnlyFromTests);
  }

  /// Returns a finding for each of [testOnly], except the members of a
  /// test-only type. A finding that no test uses names the test-only
  /// findings that use it.
  List<UnusedDeclaration> _report(
    List<Candidate> candidates,
    Set<int> testOnly,
    List<List<Location>> liveRefs,
    CrossLibraryReferences crossLib,
    String rootPath,
  ) {
    final types = {
      for (final i in testOnly)
        if (candidates[i].isType) candidates[i].key,
    };
    final reported = {
      for (final i in testOnly)
        if (!types.contains(candidates[i].containerKey))
          _verdict.finding(candidates[i], rootPath): i,
    };
    final spans = DeadSpans.of(reported.keys, rootPath);
    return [
      for (final MapEntry(key: finding, value: i) in reported.entries)
        if (_classifier
            .usesOf(candidates[i], liveRefs[i], crossLib)
            .any((use) => _testFiles.contains(use.path)))
          finding
        else
          finding.copyWith(
            onlyReferencedFrom: spans.referrersAmong(
              _classifier.externalRefs(candidates[i], liveRefs[i]),
            ),
          ),
    ]..sort(compareByLocation);
  }

  /// Whether [candidate] is outside the test files, `@visibleForTesting`
  /// doesn't mark it, and its references are known.
  bool _canBeTestOnly(Candidate candidate, ProbedReferences probedRefs) =>
      !candidate.isVisibleForTesting &&
      !_testFiles.contains(candidate.path) &&
      !probedRefs.fullReferencesFailed(candidate);
}
