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
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Adds the references that the settling finds after the first fetch to the
/// candidates, and to their namesakes in other conditional-import variants,
/// which share them, as `ConditionalImports.share` does with the first ones.
final class LateReferences {
  LateReferences({
    required List<Candidate> candidates,
    required ReferenceClassifier classifier,
    required ConditionalImports conditionalImports,
  }) : _candidates = candidates,
       _classifier = classifier,
       _conditionalImports = conditionalImports;

  final List<Candidate> _candidates;
  final ReferenceClassifier _classifier;
  final ConditionalImports _conditionalImports;

  late final _namesakes = _conditionalImports.namesakesIn(_candidates);

  /// Returns [refsByCandidate] with the references in [added], by candidate
  /// index, added to those candidates and to their namesakes.
  List<List<Location>> withAdded(
    List<List<Location>> refsByCandidate,
    Map<int, List<Location>> added,
  ) {
    final all =
        [
          for (final MapEntry(key: i, value: refs) in added.entries) ...[
            (index: i, refs: refs),
            for (final namesake in _namesakes[i])
              (
                index: namesake,
                refs: _classifier.externalRefs(_candidates[i], refs),
              ),
          ],
        ].groupFoldBy<int, Set<Location>>(
          (addition) => addition.index,
          (refs, addition) => (refs ?? {})..addAll(addition.refs),
        );
    return [
      for (final (i, refs) in refsByCandidate.indexed)
        {...refs, ...?all[i]}.toList(),
    ];
  }
}

/// Returns [refs] with the references that a lookup finds for the members
/// that the dead spans of [sweep] leave without a live use, or `null` when
/// no member needs a lookup.
Future<List<List<Location>>?> withLateReferences(
  List<List<Location>> refs,
  DeadSpans Function(List<List<Location>> refs) sweep,
  ProbedReferences probedRefs,
  InheritedUses inheritedUses,
) async {
  // A probed member's uses come only from the files that name its type, so
  // before the next round calls it dead, its full references are added.
  // The spans of round 1 are not checked this way: they count everything
  // that no live code reaches as dead, and most of that is alive again in
  // later rounds.
  final withFullRefs = await probedRefs.withFullReferences(refs, sweep(refs));
  final current = withFullRefs ?? refs;
  // A dead member's coupled overrides make the spans larger than those of
  // round 1, so a member can lack a live use for the first time here.
  return await inheritedUses.withUses(current, sweep(current)) ?? withFullRefs;
}
