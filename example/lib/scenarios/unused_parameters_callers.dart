/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

// Calls a function of unused_parameters.dart from a file that
// test/finder/unused_parameters_test.dart doesn't scan, so `--remove` keeps
// its parameter.

import 'package:sample_pkg/scenarios/unused_parameters.dart';

@pragma('vm:entry-point')
void callPing() => ping(1);
