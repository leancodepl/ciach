/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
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
