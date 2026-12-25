/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/enum_index_reads.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:collection/collection.dart';

/// Returns which of the [removable] enum values can't be removed, because that
/// would change the `index` of a value that stays, and [reads] says that the
/// code reads the `index` of the enum.
///
/// The unused values after the last one that stays change no `index`.
Future<Set<Candidate>> valuesWithReadIndexAfter(
  Iterable<Candidate> removable,
  EnumIndexReads reads,
) async {
  final byEnum = removable
      .where((candidate) => candidate.isEnumValue)
      .groupListsBy(
        (value) => (
          path: value.path,
          name: value.containerSymbol!.selectionRange.start,
        ),
      );
  final blocked = <Candidate>{};
  for (final MapEntry(key: name, value: values) in byEnum.entries) {
    final starts = {
      for (final value in values) value.symbol.selectionRange.start,
    };
    final lastKept = values.first.containerSymbol!.children!
        .where((child) => child.kind == .enum$)
        .map((child) => child.selectionRange.start)
        .lastWhereOrNull((start) => !starts.contains(start));
    if (lastKept == null) {
      continue;
    }
    final before = values
        .where((v) => v.symbol.selectionRange.start.isBefore(lastKept))
        .toList();
    if (before.isNotEmpty && await reads.of(name)) {
      blocked.addAll(before);
    }
  }
  return blocked;
}
