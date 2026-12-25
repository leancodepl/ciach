/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/util/reachability.dart';

typedef _Declaration = ({String path, DeclarationRange range});

/// Returns [unused] with each member report-only that shares an override with a
/// report-only member.
///
/// For example, when one class keeps its override of `int get x;`, the getter
/// stays, and every other class that implements it has to keep its override
/// too. Without `--also overrides`, overrides aren't findings of their own.
List<UnusedDeclaration> withOverridesKept(List<UnusedDeclaration> unused) {
  final members = unused.where((finding) => finding.container != null);
  final deleting = <_Declaration, List<UnusedDeclaration>>{};
  for (final member in members) {
    for (final declaration in _deletedWith(member)) {
      deleting.putIfAbsent(declaration, () => []).add(member);
    }
  }
  final kept = reachableFrom(
    members.where((member) => member.removalBlocked),
    (member) => _deletedWith(member).expand((d) => deleting[d]!),
  );
  return [
    for (final finding in unused)
      if (!finding.removalBlocked && kept.contains(finding))
        finding.copyWith(removalBlocked: true, hint: Verdict.keptOverrideHint)
      else
        finding,
  ];
}

/// The declarations that the removal of [member] deletes: its own and its
/// overrides.
Iterable<_Declaration> _deletedWith(UnusedDeclaration member) => [
  (path: member.filePath, range: member.range),
  for (final coupled in member.coupledRemovals)
    (path: coupled.filePath, range: coupled.range),
];
