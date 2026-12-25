/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/fetch/enum_index_reads.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/removable.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;

/// Returns [unused] with each enum value report-only whose removal would change
/// the `index` of a value that stays, when [reads] says that the code reads the
/// `index` of the enum. [candidateOf] maps each finding to its index in
/// [candidates].
///
/// The unused values after the last one that stays change no `index`. A value
/// in a variant of a conditional import is removed only with its namesakes in
/// the other variants, and a read of the `index` in one variant counts for all,
/// because the server resolves each use to one variant.
Future<List<UnusedDeclaration>> withReadIndexesKept(
  List<UnusedDeclaration> unused,
  Map<UnusedDeclaration, int> candidateOf,
  List<Candidate> candidates,
  ConditionalImports conditionalImports,
  EnumIndexReads reads,
) async {
  final shifting = _valuesBeforeOneThatStays(candidateOf, candidates);
  if (shifting.isEmpty) {
    return unused;
  }
  final namesakes = conditionalImports.namesakesIn(candidates);
  final kept = <int>{};
  for (final i in shifting) {
    final inEveryVariant = [i, ...namesakes[i]];
    for (final j in inEveryVariant) {
      if (await reads.of(_enumOf(candidates[j]))) {
        kept.addAll(inEveryVariant);
        break;
      }
    }
  }
  return [
    for (final finding in unused)
      if (kept.contains(candidateOf[finding]))
        finding.copyWith(removalBlocked: true, hint: Verdict.enumIndexHint)
      else
        finding,
  ];
}

/// The indices of the enum values that `--remove` would delete although a value
/// after them stays.
List<int> _valuesBeforeOneThatStays(
  Map<UnusedDeclaration, int> candidateOf,
  List<Candidate> candidates,
) {
  final removedByEnum =
      removableWhileTypeStays(candidates, removableIndices(candidateOf))
          .where((i) => candidates[i].isEnumValue)
          .groupListsBy((i) => _enumOf(candidates[i]));
  return [
    for (final removed in removedByEnum.values)
      if (_lastStaying(removed.map((i) => candidates[i])) case final last?)
        ...removed.where((i) => candidates[i].namePosition.name.isBefore(last)),
  ];
}

/// The position of the last value that stays when the values [removed] of one
/// enum go, or `null` when none stays.
Position? _lastStaying(Iterable<Candidate> removed) {
  final starts = {for (final value in removed) value.namePosition.name};
  return removed.first.containerSymbol!.children!
      .where((child) => child.kind == .enum$)
      .map((child) => child.selectionRange.start)
      .lastWhereOrNull((start) => !starts.contains(start));
}

DeclarationPosition _enumOf(Candidate value) =>
    (path: value.path, name: value.containerSymbol!.selectionRange.start);
