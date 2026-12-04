/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

// A private method in a library with a part. The part can call the method
// through `dynamic`, so `--remove` keeps its parameter. Scanned only by
// test/finder/unused_parameters_test.dart.

part 'unused_parameters_part.dart';

class _Tally {
  /// `step` -> UNUSED, report-only: the library has a part.
  void _add(int value, int step) => print(value);
}

@pragma('vm:entry-point')
void useTally() => _Tally()._add(1, 2);
