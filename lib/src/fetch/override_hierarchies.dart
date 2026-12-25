/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Collects the override hierarchy of each member: the member, the members
/// that it overrides and the members that override it.
library;

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

/// One override hierarchy: members that override each other.
final class OverrideHierarchy {
  OverrideHierarchy(this.members, this.candidates);

  /// The location of each member's name, such as `+` in `operator +`.
  final Set<Location> members;

  /// The members that ciach checks.
  final List<Candidate> candidates;

  /// The name of every member, such as `+` or `call`.
  String get name => candidates.first.symbol.name;

  /// Returns the references to every member, found by [referencesTo].
  Future<List<Location>> references(
    Future<List<Location>> Function(Uri uri, Position name) referencesTo,
  ) async => [
    for (final member in members)
      ...await referencesTo(.parse(member.uri), member.range.start),
  ];

  /// Whether [location], such as a definition that the server returns, points
  /// at the name of a member.
  bool hasNameAt(Location location) =>
      members.any((member) => member.covers(location));
}

/// Returns the override hierarchies of [candidates] that lie inside
/// [analysisRoot] and whose members are all known. Two candidates that override each other share one.
Future<List<OverrideHierarchy>> overrideHierarchies(
  LspClient client,
  List<Candidate> candidates, {
  required String analysisRoot,
  required int concurrency,
}) async {
  final lookup = HierarchyLookup(client);
  final membersOf = await mapPooled(
    candidates,
    concurrency,
    (candidate) => _membersOf(lookup, candidate, analysisRoot),
  );
  final hierarchyOf = <Location, OverrideHierarchy>{};
  for (final (i, members) in membersOf.indexed) {
    if (members == null) {
      continue;
    }
    // The lookups of two candidates in one hierarchy can return different
    // members, so hierarchies that share a member are merged.
    final overlapping = {for (final member in members) ?hierarchyOf[member]};
    final merged = OverrideHierarchy(
      {...members, for (final hierarchy in overlapping) ...hierarchy.members},
      [
        for (final hierarchy in overlapping) ...hierarchy.candidates,
        candidates[i],
      ],
    );
    for (final member in merged.members) {
      hierarchyOf[member] = merged;
    }
  }
  return hierarchyOf.values.toSet().toList();
}

/// Returns [candidate] and the other members of its hierarchy, or `null` when
/// one of them is outside the analysis root, such as `Object.==`, or can't be
/// found.
Future<Set<Location>?> _membersOf(
  HierarchyLookup lookup,
  Candidate candidate,
  String analysisRoot,
) async {
  final name = MemberName.of(candidate.symbol);
  final start = Location(
    uri: candidate.uri.toString(),
    range: candidate.symbol.selectionRange,
  );
  final members = {start};
  // A member of an extension overrides nothing. For an unnamed extension, the
  // lookup would return the hierarchy of the extended type, which can hold
  // every class.
  if (candidate.isInExtension) {
    return members;
  }
  final pending = [start];
  while (pending.isNotEmpty) {
    final member = pending.removeLast();
    final related = await lookup.relatedTo(member, name);
    if (related == null) {
      return null;
    }
    for (final location in related) {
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
