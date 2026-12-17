/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/prefer_declaration_in_try.dart';
import 'package:test/test.dart';

import 'fixes.dart';

/// Runs `prefer_declaration_in_try` and its fix on snippets.
abstract class DeclarationInTryTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferDeclarationInTry();
    super.setUp();
  }

  /// Checks that the declarations of [names] in [code] are flagged, in that
  /// order, with the [replacements] as the suggestions, and that the fix
  /// turns [code] into [fixed], which compiles with no diagnostics. With
  /// [fixed] `null`, checks that the fix edits nothing.
  Future<void> assertFlags(
    String code, {
    required List<String> names,
    required List<String> replacements,
    required String? fixed,
  }) async {
    await assertDiagnostics(code, [
      for (final (index, name) in names.indexed)
        lint(
          code.indexOf(RegExp('\\b$name;|\\b$name = null;')),
          name.length,
          messageContainsAll: ["'${replacements[index]}'"],
        ),
    ]);
    expect(
      await applyFixes(
        code,
        PreferDeclarationInTry.code,
        MoveDeclarationIntoTry.new,
      ),
      fixed,
    );
    if (fixed != null) {
      final file = newFile('$testPackageLibPath/fixed.dart', fixed);
      expect((await resolveFile(file.path)).diagnostics, isEmpty);
    }
  }
}
