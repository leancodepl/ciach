/*
 * AI-Provenance:
 *   model: claude-fable-5-1
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/removable.dart';
import 'package:ciach/src/settle/remove_safety.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:collection/collection.dart';

/// The types reported once, as report-only, instead of their members, by key,
/// with their hint.
typedef ReportOnlyTypes = Map<DeclKey, ({Candidate type, String hint})>;

/// Reports a type once, instead of a finding for each of its members: a dead
/// type takes its members with it, and a report-only type keeps them all.
final class WholeTypes {
  WholeTypes({required Verdict verdict}) : _verdict = verdict;

  final Verdict _verdict;

  /// Returns the types reported once, as report-only, instead of their members
  /// (see [report]):
  ///
  /// - a type that only doc comments mention, with a member in [reported];
  /// - a used enum whose values are all unused, like `enum E { a, b }` with
  ///   only `E` named, since removing the values would leave `enum E {}`.
  ///
  /// A member in [removableBefore], which an earlier round found removable,
  /// doesn't count.
  ReportOnlyTypes reportOnly(
    Map<Candidate, RefStatus> statuses,
    Set<Candidate> reported,
    Set<Candidate> removableBefore,
    RemoveSafety safety,
  ) {
    final types = {
      for (final MapEntry(key: candidate, value: status) in statuses.entries)
        if (candidate.isType)
          if (switch ((status, candidate.symbol.kind)) {
                (.docOnly, _) => Verdict.docOnlyTypeHint,
                (.used, .enum$)
                    when safety.emptiedEnums.contains(candidate.key) =>
                  Verdict.emptiedEnumHint,
                _ => null,
              }
              case final hint?)
            candidate.key: (type: candidate, hint: hint),
    };
    return {
      for (final key
          in reported
              .whereNot(removableBefore.contains)
              .map((member) => member.containerKey))
        ?key: ?types[key],
    };
  }

  /// Returns [findings] with one finding for a type, instead of one for each of
  /// its members.
  ///
  /// - A type in [reportOnlyTypes] gets one report-only finding with its hint.
  ///   Its members are not reported, so `--remove` keeps them all.
  /// - A type that is itself a removable finding, because it is unused or used
  ///   only in `with` and `implements` clauses, also removes what its members'
  ///   findings removed, like their overrides. Its members are not reported.
  ///
  /// Members of other types are still reported, and so is a member in
  /// [removableBefore], which an earlier round found removable.
  Map<Candidate, UnusedDeclaration> report(
    Map<Candidate, UnusedDeclaration> findings,
    ReportOnlyTypes reportOnlyTypes,
    Set<Candidate> removableBefore,
  ) {
    final deadTypes = {
      for (final candidate in removableIn(findings))
        if (candidate.container == null) candidate.key,
    };
    bool goesWithType(Candidate candidate) =>
        deadTypes.contains(candidate.containerKey) ||
        (reportOnlyTypes.containsKey(candidate.containerKey) &&
            !removableBefore.contains(candidate));

    final removalsOf = <DeclKey?, Set<CoupledRemoval>>{};
    for (final member in removableIn(findings)) {
      if (deadTypes.contains(member.containerKey)) {
        (removalsOf[member.containerKey] ??= {}).addAll(
          findings[member]!.coupledRemovals,
        );
      }
    }
    return {
      for (final MapEntry(key: candidate, value: finding) in findings.entries)
        if (!goesWithType(candidate))
          candidate: switch (removalsOf[candidate.key]) {
            final removals?
                when candidate.container == null && removals.isNotEmpty =>
              finding.copyWith(
                coupledRemovals: {
                  ...finding.coupledRemovals,
                  ...removals,
                }.toList(),
              ),
            _ => finding,
          },
      for (final (:type, :hint) in reportOnlyTypes.values)
        type: _verdict.finding(type, removalBlocked: true, hint: hint),
    };
  }
}
