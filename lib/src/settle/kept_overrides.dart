/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/removed_declarators.dart';
import 'package:ciach/src/settle/report_only.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/util/reachability.dart';

typedef _Declaration = ({String path, DeclarationRange range});

/// Returns [findings] with each member report-only that overrides, or is
/// overridden by, a member that stays.
///
/// [overridden] holds the names of the members that a finding overrides. One
/// that isn't in [findings] stays.
Map<Candidate, UnusedDeclaration> withFamiliesKept(
  Map<Candidate, UnusedDeclaration> findings,
  Map<UnusedDeclaration, List<DeclaratorAt>> overridden,
  String rootPath,
) {
  final members = findings.values
      .where((finding) => finding.container != null)
      .toList();
  final byName = {
    for (final member in members) member.declaratorAt(rootPath): member,
  };
  final related = <UnusedDeclaration, Set<UnusedDeclaration>>{
    for (final member in members) member: {},
  };
  void relate(UnusedDeclaration a, UnusedDeclaration b) {
    related[a]!.add(b);
    related[b]!.add(a);
  }

  final deleting = <_Declaration, UnusedDeclaration>{};
  for (final member in members) {
    for (final declaration in _deletedWith(member)) {
      relate(deleting.putIfAbsent(declaration, () => member), member);
    }
  }
  final overridingKept = <UnusedDeclaration>{};
  for (final MapEntry(key: member, value: names) in overridden.entries) {
    for (final name in names) {
      if (byName[name] case final base?) {
        relate(base, member);
      } else {
        overridingKept.add(member);
      }
    }
  }
  final kept = reachableFrom(
    overridingKept.followedBy(members.where((m) => m.removalBlocked)),
    (member) => related[member]!,
  );
  return findings.reportOnlyWhere(
    (_, finding) => !finding.removalBlocked && kept.contains(finding),
    hint: Verdict.keptOverrideHint,
  );
}

/// The declarations that the removal of [member] deletes: its own and its
/// overrides.
Iterable<_Declaration> _deletedWith(UnusedDeclaration member) => [
  (path: member.filePath, range: member.range),
  for (final coupled in member.coupledRemovals)
    (path: coupled.filePath, range: coupled.range),
];
