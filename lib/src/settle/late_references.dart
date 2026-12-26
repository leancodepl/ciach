/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/inherited_uses.dart';
import 'package:ciach/src/settle/probed_references.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Adds the references that the settling finds after the first fetch to the
/// candidates, and to their namesakes in other conditional-import variants,
/// which share them, as `ConditionalImports.share` does with the first ones.
final class LateReferences {
  LateReferences({
    required Iterable<Candidate> candidates,
    required ReferenceClassifier classifier,
    required ConditionalImports conditionalImports,
  }) : _candidates = candidates,
       _classifier = classifier,
       _conditionalImports = conditionalImports;

  final Iterable<Candidate> _candidates;
  final ReferenceClassifier _classifier;
  final ConditionalImports _conditionalImports;

  late final _namesakes = _conditionalImports.namesakesIn(_candidates);

  /// Returns [refsByCandidate] with the references in [added] added to those
  /// candidates and to their namesakes.
  Map<Candidate, List<Location>> withAdded(
    Map<Candidate, List<Location>> refsByCandidate,
    Map<Candidate, List<Location>> added,
  ) => {
    for (final MapEntry(key: candidate, value: refs) in refsByCandidate.entries)
      candidate: {
        ...refs,
        ...?added[candidate],
        for (final namesake in _namesakes[candidate]!)
          ..._classifier.externalRefs(namesake, added[namesake] ?? const []),
      }.toList(),
  };
}

/// Returns the dead spans that [sweep] finds in [refs] once a lookup has added
/// the references of the members that those spans leave without a live use, and
/// the references with the added ones, or `null` when no member needs a lookup.
Future<({Map<Candidate, List<Location>>? refs, DeadSpans spans})>
withLateReferences(
  Map<Candidate, List<Location>> refs,
  DeadSpans Function(Map<Candidate, List<Location>> refs) sweep,
  ProbedReferences probedRefs,
  InheritedUses inheritedUses,
) async {
  var spans = sweep(refs);
  // A probed member's uses come only from the files that name its type, so
  // before the next round calls it dead, its full references are added.
  // The spans of round 1 are not checked this way: they count everything
  // that no live code reaches as dead, and most of that is alive again in
  // later rounds.
  final withFullRefs = await probedRefs.withFullReferences(refs, spans);
  if (withFullRefs != null) {
    spans = sweep(withFullRefs);
  }
  // A dead member's coupled overrides make the spans larger than those of
  // round 1, so a member can lack a live use for the first time here.
  final withUses = await inheritedUses.withUses(withFullRefs ?? refs, spans);
  if (withUses != null) {
    spans = sweep(withUses);
  }
  return (refs: withUses ?? withFullRefs, spans: spans);
}
