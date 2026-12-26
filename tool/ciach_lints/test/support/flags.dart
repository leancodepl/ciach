/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Checks of the ranges that the tests mark in their code with the markers of
/// [TestCode], such as `[!x!]`.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/src/test_utilities/test_code_format.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';

/// Replaces each range that is marked in [content] with [replacement].
String replaceRanges(String content, String replacement) {
  final TestCode(:code, :ranges) = .parse(content);
  return ranges.reversed.fold(
    code,
    (code, range) => code.replaceRange(
      range.sourceRange.offset,
      range.sourceRange.end,
      replacement,
    ),
  );
}

extension FlagTesting on AnalysisRuleTest {
  /// Checks that the ranges that are marked in [content] are flagged, and
  /// nothing else. `[!` and `!]` mark a single range. `/*[0*/` and `/*0]*/`
  /// mark the first of several.
  ///
  /// [messageContainsAll] and [correctionContains] have an entry for each
  /// range, in their order, or none at all.
  Future<void> assertDiagnosticsInRanges(
    String content, {
    List<List<Pattern>> messageContainsAll = const [],
    List<Pattern> correctionContains = const [],
  }) {
    final TestCode(:code, :ranges) = .parse(content);
    return assertDiagnostics(code, [
      for (final (i, range) in ranges.indexed)
        lint(
          range.sourceRange.offset,
          range.sourceRange.length,
          messageContainsAll: messageContainsAll.elementAtOrNull(i) ?? [],
          correctionContains: correctionContains.elementAtOrNull(i),
        ),
    ]);
  }

  /// Resolves the code of [content], as [resolveWithoutDiagnostics] does, and
  /// returns the innermost node that covers the range that is marked in it.
  Future<AstNode> markedNode(String content) async {
    final TestCode(:code, range: TestCodeRange(:sourceRange)) = .parse(content);
    final unit = await resolveWithoutDiagnostics(code);
    return unit.unit.nodeCovering(
      offset: sourceRange.offset,
      length: sourceRange.length,
    )!;
  }

  /// Resolves [code], after checking that it compiles with no diagnostics.
  Future<ResolvedUnitResult> resolveWithoutDiagnostics(String code) async {
    final unit = await resolveFile(newFile(testFile.path, code).path);
    check(unit.diagnostics).isEmpty;
    return unit;
  }
}
