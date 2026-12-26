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
    await assertFixes(
      r'''
const s = [!'a\nb\nc'!];
''',
      messageContainsAll: [
        ['2 interior'],
      ],
      fixed: """
const s = '''
a
b
c''';
""",
    );
  }

  Future<void> test_twoInteriorNewlinesThenFinal() async {
    await assertFixes(
      r'''
const s = [!'a\nb\nc\n'!];
''',
      messageContainsAll: [
        ['2 interior'],
      ],
      fixed: """
const s = '''
a
b
c
''';
""",
    );
  }

  Future<void> test_doubleQuoted() async {
    await assertDiagnosticsInRanges(r'''
const s = [!"a\nb\nc"!];
''');
  }

  Future<void> test_interpolated() async {
    await assertDiagnosticsInRanges(
      r'''
String f(int x) => [!'a\n$x\n${x + 1}'!];
''',
      messageContainsAll: [
        ['2 interior'],
      ],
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
    await assertFixes(
      r'''
String f(int x) => [!'a\n$x\n${x + 1}\nb'!];
''',
      fixed: r"""
String f(int x) => '''
a
$x
${x + 1}
b''';
""",
    );
  }

  Future<void> test_quotes() async {
    await assertFixes(
      r'''
const s = [!'it\'s\n"quoted"\nend'!];
''',
      fixed: """
const s = '''
it's
"quoted"
end''';
""",
    );
  }

  Future<void> test_otherEscapesKept() async {
    await assertFixes(
      r'''
const s = [!'tab\t\n\$x\\n\nend'!];
''',
      fixed: r"""
const s = '''
tab\t
\$x\\n
end''';
""",
    );
  }

  Future<void> test_startsWithNewline() async {
    await assertFixes(
      r'''
const s = [!'\na\nb'!];
''',
      fixed: """
const s = '''

a
b''';
""",
    );
  }

  Future<void> test_tripleSingleQuotesInside() async {
    await assertFixes(
      r"""
const s = [!"a\n'''\nb"!];
""",
      fixed: '''
const s = """
a
\'\'\'
b""";
''',
    );
  }

  Future<void> test_endsWithSingleQuote() async {
    await assertFixes(
      r'''
const s = [!'a\nb\nc\''!];
''',
      fixed: '''
const s = """
a
b
c'""";
''',
    );
  }

  Future<void> test_trailingWhitespace() async {
    await assertFixes(r'''
const s = [!'a \nb\nc'!];
''', fixed: null);
  }

  Future<void> test_bothTripleQuotesInside() async {
    await assertFixes(r'''
const s = [!'a\n\'\'\'\n"""'!];
''', fixed: null);
  }
}
