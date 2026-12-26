/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/cross_library_refs.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/needed_clause_types.dart';
import 'package:ciach/src/settle/needed_constructors.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Keeps the removable findings that the code left after `--remove` needs.
/// What is left is known only once the rounds settle.
final class NeededDeclarations {
  NeededDeclarations({required this.constructors, required this.clauseTypes});

  final NeededConstructors constructors;
  final NeededClauseTypes clauseTypes;

  /// Keeps the needed declarations among the removable [findings], and returns
  /// the findings without them, or `null` when there are none to keep. The
  /// references of the candidates are [refsByCandidate] and [crossLib].
  Future<Map<Candidate, UnusedDeclaration>?> keepIn(
    Map<Candidate, UnusedDeclaration> findings,
    Map<Candidate, List<Location>> refsByCandidate,
    CrossLibraryReferences crossLib,
  ) async {
    final kept = {
      ...await constructors.keepIn(findings),
      ...await clauseTypes.keepIn(findings, refsByCandidate, crossLib),
    };
    return kept.isEmpty
        ? null
        : {
            for (final MapEntry(key: candidate, value: finding)
                in findings.entries)
              if (!kept.contains(candidate)) candidate: finding,
          };
  }
}
