/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// A `visibleForTesting` that `package:meta` doesn't declare marks nothing.
//
// Expected test-only findings:
// - `markedByLocalAnnotation`
//
// Also expected as test-only, unless `--no-transitive` is given:
// - `visibleForTesting`, which only `markedByLocalAnnotation` uses
// - `_Local`, which only `visibleForTesting` uses

class _Local {
  const _Local();
}

const visibleForTesting = _Local();

@visibleForTesting
void markedByLocalAnnotation() {}
