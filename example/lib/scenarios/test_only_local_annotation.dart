/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// A `visibleForTesting` that `package:meta` doesn't declare marks nothing.
// Expected test-only findings: `markedByLocalAnnotation`, and unless
// `--no-transitive` is given, `visibleForTesting` and `_Local`, which only it
// uses.

class _Local {
  const _Local();
}

const visibleForTesting = _Local();

@visibleForTesting
void markedByLocalAnnotation() {}
