/*
 * AI-Provenance:
 *   model: claude-fable-5-1
 *   harness: Claude Code
 */

/// The findings that `--remove` deletes, and the types that they take members
/// from.
library;

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:collection/collection.dart';

/// The candidates in [findings] whose finding `--remove` deletes.
Set<Candidate> removableIn(Map<Candidate, UnusedDeclaration> findings) => {
  for (final MapEntry(key: candidate, value: finding) in findings.entries)
    if (!finding.removalBlocked) candidate,
};

/// Returns the candidates in [removable] except the members of a type that is in
/// [removable] too. Removing every value of an enum is safe only together with
/// the enum, so it says nothing about a round in which the enum stays.
Iterable<Candidate> removableWhileTypeStays(Set<Candidate> removable) {
  final types = {
    for (final candidate in removable)
      if (candidate.isType) candidate.key,
  };
  return removable.whereNot(
    (candidate) => types.contains(candidate.containerKey),
  );
}

/// Returns, by key, each class, mixin or extension with a member in
/// [removable]: its outline, and how many of its members are in [removable].
/// A local function is not a member.
Map<DeclKey, ({Outline? outline, int removable})> removableMembers(
  Set<Candidate> removable,
) => {
  for (final MapEntry(:key, value: members)
      in removable
          .whereNot((candidate) => candidate.isLocalFunctionOfMember)
          .groupListsBy((candidate) => candidate.containerKey)
          .entries)
    ?key: (outline: members.first.containerOutline, removable: members.length),
};
