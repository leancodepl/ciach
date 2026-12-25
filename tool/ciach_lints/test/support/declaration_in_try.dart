/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach_lints/src/prefer_declaration_in_try.dart';

import 'fixes.dart';

/// Runs `prefer_declaration_in_try` and its fix on snippets.
abstract class DeclarationInTryTest() extends FixTest {
  @override
  void setUp() {
    rule = PreferDeclarationInTry();
    super.setUp();
  }

  @override
  FixProducer get fix => MoveDeclarationIntoTry.new;

  /// Checks that the variables that are the keys of [replacements] are
  /// flagged where [code] first names them, with the values as the
  /// suggestions, and that the fix turns [code] into [fixed], as [assertFix]
  /// does.
  Future<void> assertMoves(
    String code,
    Map<String, String> replacements, {
    required String? fixed,
  }) async {
    await assertDiagnostics(code, [
      for (final MapEntry(key: name, value: replacement)
          in replacements.entries)
        lint(
          code.indexOf(' $name') + 1,
          name.length,
          messageContainsAll: ["'$replacement'"],
        ),
    ]);
    await assertFix(code, fixed);
  }
}
