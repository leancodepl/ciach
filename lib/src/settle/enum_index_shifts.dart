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
import 'package:ciach/src/settle/report_only.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;

/// Returns [findings] with each enum value report-only whose removal would
/// change the `index` of a value that stays, when [reads] says that the code
/// reads the `index` of the enum. [candidates] are all the candidates of the
/// run.
///
/// The unused values after the last one that stays change no `index`. A value
/// in a variant of a conditional import is removed only with its namesakes in
/// the other variants, and a read of the `index` in one variant counts for all,
/// because the server resolves each use to one variant.
Future<Map<Candidate, UnusedDeclaration>> withReadIndexesKept(
  Map<Candidate, UnusedDeclaration> findings,
  Iterable<Candidate> candidates,
  ConditionalImports conditionalImports,
  EnumIndexReads reads,
) async {
  final shifting = _valuesBeforeOneThatStays(findings);
  if (shifting.isEmpty) {
    return findings;
  }
  final namesakes = conditionalImports.namesakesIn(candidates);
  final kept = <Candidate>{};
  for (final value in shifting) {
    final inEveryVariant = [value, ...namesakes[value]!];
    for (final variant in inEveryVariant) {
      if (await reads.of(_enumOf(variant))) {
        kept.addAll(inEveryVariant);
        break;
      }
    }
  }
  return findings.reportOnlyWhere(
    (candidate, _) => kept.contains(candidate),
    hint: Verdict.enumIndexHint,
  );
}

/// The enum values that `--remove` would delete although a value after them
/// stays.
List<Candidate> _valuesBeforeOneThatStays(
  Map<Candidate, UnusedDeclaration> findings,
) {
  final removedByEnum = removableWhileTypeStays(
    removableIn(findings),
  ).where((candidate) => candidate.isEnumValue).groupListsBy(_enumOf);
  return [
    for (final removed in removedByEnum.values)
      if (_lastStaying(removed) case final last?)
        ...removed.where((value) => value.namePosition.name.isBefore(last)),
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
