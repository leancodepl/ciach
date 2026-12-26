/*
 * AI-Provenance:
 *   model: claude-fable-5-1
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/cross_library_refs.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/removable.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/util/reachability.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

/// With `transitive`, which candidates no live code reaches: every removable
/// finding starts dead, and only a reference from live code revives it (see
/// [unreached]), so dead cycles stay dead.
final class TransitiveSweep {
  TransitiveSweep({
    required ReferenceClassifier classifier,
    required Verdict verdict,
  }) : _classifier = classifier,
       _verdict = verdict;

  final ReferenceClassifier _classifier;
  final Verdict _verdict;

  /// The spans of every candidate no live code reaches, all of them assumed
  /// dead to begin with.
  DeadSpans allUnreached(
    Map<Candidate, List<Location>> refsByCandidate,
    String rootPath,
  ) => sweep(refsByCandidate, .empty, {
    for (final candidate in refsByCandidate.keys)
      candidate: _verdict.finding(candidate),
  }, rootPath);

  /// The spans of the removable [findings] no live reference reaches.
  /// [crossLib] sites count as references.
  DeadSpans sweep(
    Map<Candidate, List<Location>> refsByCandidate,
    CrossLibraryReferences crossLib,
    Map<Candidate, UnusedDeclaration> findings,
    String rootPath,
  ) {
    final spans = DeadSpans.of(findings.values, rootPath);
    final candidateOf = {
      for (final MapEntry(key: candidate, value: finding) in findings.entries)
        finding: candidate,
    };
    final removable = removableIn(findings);
    // A type's own entry in a clause counts as one of its containers, so
    // that the entry doesn't keep the type alive.
    Iterable<Candidate> containers(String path, Position position) => [
      for (final owner in spans.ownersOf(path, position)) candidateOf[owner]!,
    ];
    final uses = [
      for (final candidate in removable)
        for (final (:path, :position) in _classifier.usesOf(
          candidate,
          refsByCandidate[candidate]!,
          crossLib,
        ))
          (target: candidate, containers: containers(path, position)),
    ];
    final dead = unreached(removable, uses);
    return .of(dead.map((candidate) => findings[candidate]!), rootPath);
  }

  /// [refsByCandidate] less the references inside [deadSpans].
  static Map<Candidate, List<Location>> liveRefs(
    Map<Candidate, List<Location>> refsByCandidate,
    DeadSpans deadSpans,
  ) => {
    for (final MapEntry(key: candidate, value: refs) in refsByCandidate.entries)
      candidate: deadSpans.liveAmong(refs),
  };
}
