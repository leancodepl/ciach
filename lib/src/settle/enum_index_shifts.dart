/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/enum_index_reads.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:collection/collection.dart';

/// Returns [unused] with each enum value report-only whose removal would change
/// the `index` of a value that stays, when [reads] says that the code reads the
/// `index` of the enum. [candidateOf] maps each finding to its index in
/// [candidates].
///
/// The unused values after the last one that stays change no `index`.
Future<List<UnusedDeclaration>> withReadIndexesKept(
  List<UnusedDeclaration> unused,
  Map<UnusedDeclaration, int> candidateOf,
  List<Candidate> candidates,
  EnumIndexReads reads,
) async {
  final removable = [
    for (final finding in unused)
      if (!finding.removalBlocked) candidates[candidateOf[finding]!],
  ];
  final removedTypes = {
    for (final candidate in removable)
      if (candidate.isType) candidate.key,
  };
  final valuesByEnum = removable
      .where(
        (candidate) =>
            candidate.isEnumValue &&
            !removedTypes.contains(candidate.containerKey),
      )
      .groupListsBy(
        (value) => (
          path: value.path,
          name: value.containerSymbol!.selectionRange.start,
        ),
      );
  final kept = <Candidate>{};
  for (final MapEntry(key: name, value: values) in valuesByEnum.entries) {
    final removed = {for (final value in values) value.namePosition.name};
    final lastStaying = values.first.containerSymbol!.children!
        .where((child) => child.kind == .enum$)
        .map((child) => child.selectionRange.start)
        .lastWhereOrNull((start) => !removed.contains(start));
    final before = values
        .where(
          (value) =>
              lastStaying != null &&
              value.namePosition.name.isBefore(lastStaying),
        )
        .toList();
    if (before.isNotEmpty && await reads.of(name)) {
      kept.addAll(before);
    }
  }
  return [
    for (final finding in unused)
      if (kept.contains(candidates[candidateOf[finding]!]))
        finding.copyWith(removalBlocked: true, hint: Verdict.enumIndexHint)
      else
        finding,
  ];
}
