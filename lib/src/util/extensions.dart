/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

extension StringExtensions on String {
  int? indexOfOrNull(Pattern pattern, [int start = 0]) =>
      switch (indexOf(pattern, start)) {
        -1 => null,
        final index => index,
      };

  /// This non-nullable type name without its type arguments: `Map` for
  /// `Map<String, int>`.
  String get withoutTypeArguments =>
      indexOfOrNull('<')?.let((index) => substring(0, index).trimRight()) ??
      this;
}

extension SortedList<E> on List<E> {
  /// Returns the index of the first element that [isBefore] rejects, by a binary
  /// search. [isBefore] must accept every element before that one, and none
  /// after it.
  int firstIndexWhereNot(bool Function(E element) isBefore) {
    var low = 0;
    var high = length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (isBefore(this[middle])) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }
}

extension Let<T extends Object> on T {
  /// [transform] applied to this, for chaining after `?.`.
  R let<R>(R Function(T it) transform) => transform(this);
}

extension FutureExtensions on Future<void> {
  /// Completes when this future does, discarding any error it completes with.
  Future<void> ignoringErrors() async {
    try {
      await this;
    } on Object {
      // Deliberately ignored.
    }
  }
}
