/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/late_references.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// The candidates whose references came from `probeMembers`: the uses it
/// found in the files that name their type, which need not be all of them.
///
/// Such uses prove a member used, unless they all lie in dead code: a use
/// elsewhere, through a value whose type the file doesn't name, may still
/// keep it alive. Before the transitive sweep calls such a member dead, the
/// server's full references of the member are added to the probed uses, and
/// to the references of its namesakes in other conditional-import variants,
/// which share them. The same is done before such a member is reported as
/// used only in tests.
final class ProbedReferences {
  ProbedReferences({
    required ReferenceFetch fetch,
    required LateReferences late,
    required Set<Candidate> probed,
  }) : _fetch = fetch,
       _late = late,
       _probed = {...probed};

  final ReferenceFetch _fetch;
  final LateReferences _late;

  /// The probed candidates whose full references haven't been fetched yet.
  final Set<Candidate> _probed;

  /// The probed candidates whose full references the server failed to find.
  final _unfetched = <Candidate>{};

  /// Returns [refsByCandidate] with its full references added to each
  /// probed candidate that the dead [spans] leave without a live use, and to
  /// its namesakes, or `null` when no such candidate is left to fetch.
  ///
  /// Such a candidate's probed uses all lie in dead code, but the files that
  /// the probe read may not hold all its uses: `make().close()` calls
  /// `Helper.close` in a file that never names `Helper`. So ciach asks the
  /// server for every reference before it calls the candidate dead. The added
  /// references can only shrink the spans, so a candidate is asked for at
  /// most once.
  Future<Map<Candidate, List<Location>>?> withFullReferences(
    Map<Candidate, List<Location>> refsByCandidate,
    DeadSpans spans,
  ) => withFullReferencesOf(refsByCandidate, [
    for (final MapEntry(key: candidate, value: refs) in refsByCandidate.entries)
      if (_probed.contains(candidate) && spans.liveAmong(refs).isEmpty)
        candidate,
  ]);

  /// Whether the server failed to find the full references of the probed
  /// [candidate], which leaves it with the uses that the probe found.
  bool fullReferencesFailed(Candidate candidate) =>
      _unfetched.contains(candidate);

  /// Returns [refsByCandidate] with its full references added to each
  /// probed candidate among [candidates], and to its namesakes, or `null` when
  /// none of [candidates] is a probed candidate whose references haven't been
  /// fetched yet.
  Future<Map<Candidate, List<Location>>?> withFullReferencesOf(
    Map<Candidate, List<Location>> refsByCandidate,
    Iterable<Candidate> candidates,
  ) async {
    final unsure = candidates.where(_probed.contains).toList();
    if (unsure.isEmpty) {
      return null;
    }
    _probed.removeAll(unsure);
    final fetched = await _fetch.references(
      unsure,
      totalFiles: unsure.map((c) => c.path).toSet().length,
    );
    _unfetched.addAll(unsure.whereNot(fetched.containsKey));
    return _late.withAdded(refsByCandidate, fetched);
  }
}
