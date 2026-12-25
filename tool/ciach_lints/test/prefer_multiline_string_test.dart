/*
 * AI-Provenance:
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/prefer_multiline_string.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferMultilineStringTest);
  });
}

@reflectiveTest
class PreferMultilineStringTest() extends FixTest {
  @override
  void setUp() {
    rule = PreferMultilineString();
    super.setUp();
  }

  @override
  FixProducer get fix => ConvertToMultilineString.new;

  Future<void> test_noNewlines() async {
    await assertNoDiagnostics('''
const s = 'plain';
''');
  }

  Future<void> test_finalNewlineOnly() async {
    await assertNoDiagnostics(r'''
const s = 'line\n';
''');
  }

  Future<void> test_oneInteriorNewline() async {
    await assertNoDiagnostics(r'''
const s = 'a\nb';
''');
  }

  Future<void> test_oneInteriorNewlineThenFinal() async {
    await assertNoDiagnostics(r'''
const s = '\n\n';
''');
  }

  Future<void> test_oneInteriorNewlineBetweenInterpolations() async {
    await assertNoDiagnostics(r'''
String f(Object result, int stdout, int stderr) => '$stdout\n$stderr';
''');
  }

  Future<void> test_twoInteriorNewlines() async {
    const code = r'''
const s = 'a\nb\nc';
''';
    await assertFlags(code, r"'a\nb\nc'", messageContainsAll: ['2 interior']);
    await assertFix(code, """
const s = '''
a
b
c''';
""");
  }

  Future<void> test_twoInteriorNewlinesThenFinal() async {
    const code = r'''
const s = 'a\nb\nc\n';
''';
    await assertFlags(code, r"'a\nb\nc\n'", messageContainsAll: ['2 interior']);
    await assertFix(code, """
const s = '''
a
b
c
''';
""");
  }

  Future<void> test_doubleQuoted() async {
    await assertFlags(r'''
const s = "a\nb\nc";
''', r'"a\nb\nc"');
  }

  Future<void> test_interpolated() async {
    await assertFlags(
      r'''
String f(int x) => 'a\n$x\n${x + 1}';
''',
      r"'a\n$x\n${x + 1}'",
      messageContainsAll: ['2 interior'],
    );
  }

  Future<void> test_interpolatedNewlinesCountedAcrossParts() async {
    await assertNoDiagnostics(r'''
String f(int x) => 'a\n$x\n';
''');
  }

  Future<void> test_escapedBackslash() async {
    await assertNoDiagnostics(r'''
const s = 'a\\nb\\nc';
''');
  }

  Future<void> test_rawString() async {
    await assertNoDiagnostics(r'''
const s = r'a\nb\nc';
''');
  }

  Future<void> test_multilineString() async {
    await assertNoDiagnostics(r"""
const s = '''
a\nb\nc''';
""");
  }

  Future<void> test_textAfterTheLastInterpolation() async {
    await assertFix(
      r'''
String f(int x) => 'a\n$x\n${x + 1}\nb';
''',
      r"""
String f(int x) => '''
a
$x
${x + 1}
b''';
""",
    );
  }

  Future<void> test_quotes() async {
    await assertFix(
      r'''
const s = 'it\'s\n"quoted"\nend';
''',
      """
const s = '''
it's
"quoted"
end''';
""",
    );
  }

  Future<void> test_otherEscapesKept() async {
    await assertFix(
      r'''
const s = 'tab\t\n\$x\\n\nend';
''',
      r"""
const s = '''
tab\t
\$x\\n
end''';
""",
    );
  }

  Future<void> test_startsWithNewline() async {
    await assertFix(
      r'''
const s = '\na\nb';
''',
      """
const s = '''

a
b''';
""",
    );
  }

  Future<void> test_tripleSingleQuotesInside() async {
    await assertFix(
      r"""
const s = "a\n'''\nb";
""",
      '''
const s = """
a
\'\'\'
b""";
''',
    );
  }

  Future<void> test_endsWithSingleQuote() async {
    await assertFix(
      r'''
const s = 'a\nb\nc\'';
''',
      '''
const s = """
a
b
c'""";
''',
    );
  }

  Future<void> test_trailingWhitespace() async {
    await assertFix(r'''
const s = 'a \nb\nc';
''', null);
  }

  Future<void> test_bothTripleQuotesInside() async {
    await assertFix(r'''
const s = 'a\n\'\'\'\n"""';
''', null);
  }
}
