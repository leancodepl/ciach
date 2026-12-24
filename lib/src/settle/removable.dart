/*
 * AI-Provenance:
 *   model: claude-fable-5-1
 *   harness: Claude Code
 */

/// The findings a round lets `--remove` delete, by candidate index, and the
/// types they take members from.
library;

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:collection/collection.dart';

/// The candidate indices of the findings in [candidateOf] that `--remove`
/// deletes.
Set<int> removableIndices(Map<UnusedDeclaration, int> candidateOf) => {
  for (final MapEntry(key: finding, value: i) in candidateOf.entries)
    if (!finding.removalBlocked) i,
};

/// Returns the indices in [removable] except those of the members of a type
/// that is in [removable] too. Removing every value of an enum is safe only
/// together with the enum, so it says nothing about a round in which the enum
/// stays.
Iterable<int> removableWhileTypeStays(
  List<Candidate> candidates,
  Set<int> removable,
) {
  final types = {
    for (final i in removable)
      if (candidates[i].isType) candidates[i].key,
  };
  return removable.whereNot((i) => types.contains(candidates[i].containerKey));
}

/// Returns, by key, each class, mixin or extension with a member in
/// [removable]: its outline, and how many of its members are in [removable].
/// A local function is not a member.
Map<DeclKey, ({Outline? outline, int removable})> removableMembers(
  List<Candidate> candidates,
  Set<int> removable,
) => {
  for (final MapEntry(:key, value: members)
      in removable
          .map((i) => candidates[i])
          .whereNot((candidate) => candidate.isLocalFunctionOfMember)
          .groupListsBy((candidate) => candidate.containerKey)
          .entries)
    ?key: (outline: members.first.containerOutline, removable: members.length),
};
