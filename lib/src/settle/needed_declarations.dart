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

  /// Keeps the needed declarations among the removable findings, and returns
  /// the findings without them, or `null` when there are none to keep.
  /// [candidateOf] maps each finding to its index in [candidates], whose
  /// references are [refsByCandidate] and [crossLib].
  Future<Map<UnusedDeclaration, int>?> keepIn(
    List<Candidate> candidates,
    Map<UnusedDeclaration, int> candidateOf,
    List<List<Location>> refsByCandidate,
    CrossLibraryReferences crossLib,
  ) async {
    final kept = {
      ...await constructors.keepIn(candidates, candidateOf),
      ...await clauseTypes.keepIn(
        candidates,
        candidateOf,
        refsByCandidate,
        crossLib,
      ),
    };
    return kept.isEmpty
        ? null
        : {
            for (final MapEntry(key: finding, value: i) in candidateOf.entries)
              if (!kept.contains(candidates[i])) finding: i,
          };
  }
}
