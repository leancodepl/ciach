/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/fetch/inherited_member_uses.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/late_references.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/transitive.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// The uses of the members of classes and mixins through the members of other
/// types that a subtype inherits along with them, which the reference search
/// misses (see [findInheritedMemberUses]).
///
/// They are looked up only for a member that a round would call unused or
/// doc-only, and added to its references and to those of its namesakes in
/// other conditional-import variants. A member that the lookup leaves out is
/// kept.
final class InheritedUses {
  InheritedUses({
    required LspClient client,
    required ReferenceFetch fetch,
    required LateReferences late,
    required ReferenceClassifier classifier,
    required List<Candidate> candidates,
    required int concurrency,
  }) : _client = client,
       _fetch = fetch,
       _late = late,
       _classifier = classifier,
       _candidates = candidates,
       _lookup = .new(client),
       _concurrency = concurrency,
       _pending = {
         for (final (i, candidate) in candidates.indexed)
           if (candidate.isClassOrMixinMember) i,
       };

  final LspClient _client;
  final ReferenceFetch _fetch;
  final LateReferences _late;
  final ReferenceClassifier _classifier;
  final List<Candidate> _candidates;
  final HierarchyLookup _lookup;
  final int _concurrency;

  /// The file and the position of the name of each candidate.
  late final _names = {
    for (final candidate in _candidates)
      (candidate.path, candidate.symbol.selectionRange.start),
  };

  /// The indexes of the members that haven't been looked up yet.
  final Set<int> _pending;

  /// The members that the lookup left out.
  final _kept = <Candidate>{};

  /// Whether [candidate] has to be kept because the lookup left it out.
  bool keeps(Candidate candidate) => _kept.contains(candidate);

  /// Returns [refsByCandidate] with the uses added to each member that the
  /// dead [spans] leave without a live use, and to its namesakes.
  ///
  /// Returns [refsByCandidate] itself when no member needs a lookup. A member
  /// is looked up at most once.
  Future<List<List<Location>>> withUses(
    List<List<Location>> refsByCandidate,
    DeadSpans spans,
  ) async {
    final liveRefs = TransitiveSweep.liveRefs(refsByCandidate, spans);
    final unsure = _pending
        .where(
          (i) =>
              _classifier.classify(_candidates[i], liveRefs[i], .empty) !=
              .used,
        )
        .toList();
    if (unsure.isEmpty) {
      return refsByCandidate;
    }
    _pending.removeAll(unsure);
    final members = [for (final i in unsure) _candidates[i]];
    final usesOf = await findInheritedMemberUses(
      client: _client,
      lookup: _lookup,
      members: members,
      isChecked: (member) =>
          SourceIndex.filePathOf(
            member.uri,
          )?.let((path) => _names.contains((path, member.range.start))) ??
          false,
      concurrency: _concurrency,
    );
    _kept.addAll(members.whereNot(usesOf.containsKey));
    await _fetch.semanticTokensFor(_client, usesOf.values.toList());
    return _late.withAdded(refsByCandidate, {
      for (final i in unsure) i: ?usesOf[_candidates[i]],
    });
  }
}
