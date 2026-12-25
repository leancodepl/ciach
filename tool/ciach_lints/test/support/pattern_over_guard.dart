/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach_lints/src/prefer_pattern_over_guard.dart';

import 'fixes.dart';
import 'flags.dart';

/// Declarations that the snippets of the tests match on.
const _types = '''
enum Kind { a, b }

class Token {
  Token(this.kind, this.flag, this.text);
  final Kind kind;
  final bool flag;
  final String? text;
}
''';

/// Runs `prefer_pattern_over_guard` and its fix on snippets after [_types].
abstract class PatternOverGuardTest() extends FixTest {
  @override
  void setUp() {
    rule = PreferPatternOverGuard();
    super.setUp();
  }

  @override
  FixProducer get fix => MoveGuardIntoPattern.new;

  /// Checks that the `when` clause at the end of [guardedPattern] in
  /// [snippet] is flagged with [replacement] in the correction, and that the
  /// fix replaces [guardedPattern] with [replacement].
  Future<void> assertMoves(
    String snippet,
    String guardedPattern,
    String replacement,
  ) async {
    final code = '$_types\n$snippet';
    await assertFlags(
      code,
      guardedPattern.substring(guardedPattern.indexOf('when ')),
      correctionContains: "'$replacement'",
    );
    await assertFix(code, code.replaceFirst(guardedPattern, replacement));
  }

  Future<void> assertKeeps(String snippet) =>
      assertNoDiagnostics('$_types\n$snippet');
}
