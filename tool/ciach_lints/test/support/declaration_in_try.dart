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

  /// Checks that the variables that are marked in [content] are flagged with
  /// [replacements] as the suggestions, and that the fix turns the code into
  /// [fixed], as [assertFixes] does.
  Future<void> assertMoves(
    String content,
    List<String> replacements, {
    required String? fixed,
  }) => assertFixes(
    content,
    messageContainsAll: [
      for (final replacement in replacements) ["'$replacement'"],
    ],
    fixed: fixed,
  );
}
