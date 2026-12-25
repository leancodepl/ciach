/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Collects the override hierarchy of each operator: the operator, the
/// operators that it overrides and the operators that override it.
library;

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// One override hierarchy: operators that override each other.
final class OperatorHierarchy {
  OperatorHierarchy(this.members, this.candidates);

  /// The location of each member's name, such as `+` in `operator +`.
  final Set<Location> members;

  /// The members that ciach checks.
  final List<Candidate> candidates;

  /// The name of every member, such as `+` or `[]=`.
  MemberName get name => .of(candidates.first.symbol);
}

/// Returns the override hierarchies of [operators] that lie inside
/// [analysisRoot]. Two operators that override each other share one.
///
/// `==` is always left out, because every `==` overrides `Object.==`.
Future<List<OperatorHierarchy>> operatorHierarchies(
  HierarchyLookup lookup,
  List<Candidate> operators, {
  required String analysisRoot,
  required int concurrency,
}) async {
  // Skipping `==` here saves the requests that would only reach `Object.==`.
  final lookedUp = operators.where((o) => o.symbol.name != '==').toList();
  final membersOf = await mapPooled(
    lookedUp,
    concurrency,
    (operator) => _membersOf(lookup, operator, analysisRoot),
  );
  final hierarchyOf = <Location, OperatorHierarchy>{};
  for (final (i, members) in membersOf.indexed) {
    if (members == null) {
      continue;
    }
    // The lookups of two operators in one hierarchy can return different
    // members, so hierarchies that share a member are merged.
    final overlapping = {for (final member in members) ?hierarchyOf[member]};
    final merged = OperatorHierarchy(
      {...members, for (final hierarchy in overlapping) ...hierarchy.members},
      [
        for (final hierarchy in overlapping) ...hierarchy.candidates,
        lookedUp[i],
      ],
    );
    for (final member in merged.members) {
      hierarchyOf[member] = merged;
    }
  }
  return hierarchyOf.values.toSet().toList();
}

/// Returns [operator] and the other members of its hierarchy, or `null` when
/// one of them is outside the analysis root, such as `Object.==`.
Future<Set<Location>?> _membersOf(
  HierarchyLookup lookup,
  Candidate operator,
  String analysisRoot,
) async {
  final name = MemberName.of(operator.symbol);
  final start = Location(
    uri: operator.uri.toString(),
    range: operator.symbol.selectionRange,
  );
  final members = {start};
  // An operator of an extension overrides nothing. For an unnamed extension,
  // the lookup would return the hierarchy of the extended type, which can hold
  // every class.
  if (operator.isInExtension) {
    return members;
  }
  final pending = [start];
  while (pending.isNotEmpty) {
    final member = pending.removeLast();
    for (final location in await lookup.relatedTo(member, name)) {
      final path = SourceIndex.filePathOf(location.uri);
      if (path == null || !analysisRootContains(analysisRoot, path)) {
        return null;
      }
      if (members.add(location)) {
        pending.add(location);
      }
    }
  }
  return members;
}
