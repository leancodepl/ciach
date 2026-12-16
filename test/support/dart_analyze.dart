/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

/// Runs `dart analyze` on [path] with analytics off. With analytics on, a
/// busy machine sometimes made `dart analyze` crash with exit code 4 while it
/// sent them.
Future<ProcessResult> dartAnalyze(String path) => Process.run(
  Platform.resolvedExecutable,
  ['--suppress-analytics', 'analyze', path],
);
