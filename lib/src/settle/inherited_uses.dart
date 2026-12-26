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
    required Iterable<Candidate> candidates,
    required int concurrency,
  }) : _client = client,
       _fetch = fetch,
       _late = late,
       _classifier = classifier,
       _lookup = .new(client),
       _concurrency = concurrency,
       _names = {for (final candidate in candidates) candidate.namePosition},
       _pending = candidates.where((c) => c.isClassOrMixinMember).toSet();

  final LspClient _client;
  final ReferenceFetch _fetch;
  final LateReferences _late;
  final ReferenceClassifier _classifier;
  final HierarchyLookup _lookup;
  final int _concurrency;

  /// The position of the name of each candidate.
  final Set<DeclarationPosition> _names;

  /// The members that haven't been looked up yet.
  final Set<Candidate> _pending;

  /// The members that the lookup left out.
  final _kept = <Candidate>{};

  /// Whether [candidate] has to be kept because the lookup left it out.
  bool keeps(Candidate candidate) => _kept.contains(candidate);

  /// Returns [refsByCandidate] with the uses added to each member that the
  /// dead [spans] leave without a live use, and to its namesakes.
  ///
  /// Returns `null` when no member needs a lookup. A member is looked up at
  /// most once.
  Future<Map<Candidate, List<Location>>?> withUses(
    Map<Candidate, List<Location>> refsByCandidate,
    DeadSpans spans,
  ) async {
    final unsure = _pending
        .where(
          (member) =>
              _classifier.classify(
                member,
                spans.liveAmong(refsByCandidate[member]!),
                .empty,
              ) !=
              .used,
        )
        .toList();
    if (unsure.isEmpty) {
      return null;
    }
    _pending.removeAll(unsure);
    final usesOf = await findInheritedMemberUses(
      client: _client,
      lookup: _lookup,
      members: unsure,
      isChecked: (member) =>
          SourceIndex.filePathOf(member.uri)?.let(
            (path) => _names.contains((path: path, name: member.range.start)),
          ) ??
          false,
      concurrency: _concurrency,
    );
    _kept.addAll(unsure.whereNot(usesOf.containsKey));
    await _fetch.semanticTokensFor(usesOf.values);
    return _late.withAdded(refsByCandidate, usesOf);
  }
}
