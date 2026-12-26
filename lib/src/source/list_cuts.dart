/// Cuts items out of a comma-separated list, such as the variables of
/// `int a = 1, b = 2` or the types of `implements A, B`.
library;

import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Range;

/// Returns each group of adjacent [items] that [isRemoved] accepts, and the
/// [Range] that deletes it, its `cut`.
///
/// A group is cut out with the comma after it: in `a, b, c`, removing `b`
/// deletes `b, `. A group that ends the list goes with the comma before it:
/// removing `c` deletes `, c`. The range is `null` when the group is the whole
/// list, because then the caller deletes the whole statement or clause instead.
Iterable<({List<T> removed, Range? cut})> listCuts<T>(
  Iterable<T> items, {
  required Range Function(T item) rangeOf,
  required bool Function(T item) isRemoved,
}) sync* {
  final groups = items
      .splitBetween((a, b) => isRemoved(a) != isRemoved(b))
      .toList();
  for (final (i, group) in groups.indexed) {
    if (isRemoved(group.first)) {
      yield (
        removed: group,
        cut: switch (i) {
          _ when i + 1 < groups.length => .new(
            start: rangeOf(group.first).start,
            end: rangeOf(groups[i + 1].first).start,
          ),
          > 0 => .new(
            start: rangeOf(groups[i - 1].last).end,
            end: rangeOf(group.last).end,
          ),
          _ => null,
        },
      );
    }
  }
}
