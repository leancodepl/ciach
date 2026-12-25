/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Checks of the code that a rule flags, and of the code that it leaves.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';

extension FlagTesting on AnalysisRuleTest {
  /// Checks that the first occurrence of [flagged] in [code] is flagged, and
  /// nothing else.
  Future<void> assertFlags(
    String code,
    String flagged, {
    List<Pattern> messageContainsAll = const [],
    Pattern? correctionContains,
  }) => assertDiagnostics(code, [
    lint(
      code.indexOf(flagged),
      flagged.length,
      messageContainsAll: messageContainsAll,
      correctionContains: correctionContains,
    ),
  ]);

  /// Checks that each snippet of [flagged] is flagged in [code], and nothing
  /// else. The snippets start in [code] in the order of the list.
  Future<void> assertFlagsAll(String code, List<String> flagged) async {
    var start = -1;
    await assertDiagnostics(code, [
      for (final snippet in flagged)
        lint(start = code.indexOf(snippet, start + 1), snippet.length),
    ]);
  }

  /// Resolves [code], after checking that it compiles with no diagnostics.
  Future<ResolvedUnitResult> resolveWithoutDiagnostics(String code) async {
    final unit = await resolveFile(newFile(testFile.path, code).path);
    check(unit.diagnostics).isEmpty;
    return unit;
  }
}
