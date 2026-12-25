/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/avoid_from_ltrb.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/jaspr.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidFromLtrbTest);
  });
}

@reflectiveTest
class AvoidFromLtrbTest() extends FixTest {
  @override
  void setUp() {
    rule = AvoidFromLtrb();
    super.setUp();
    addJasprPackage();
  }

  @override
  FixProducer get fix => NameSides.new;

  /// Checks that the rule and its fix replace [flagged] in [snippet], after
  /// the `package:jaspr` import, with [replacement].
  Future<void> assertBecomes(
    String snippet,
    String flagged,
    String replacement,
  ) => assertReplaces('$jasprImport$snippet', flagged, replacement);

  Future<void> test_fourEqualSides_becomeAll() async {
    await assertBecomes(
      'const s = Styles(padding: .fromLTRB(.zero, .zero, .zero, .zero));\n',
      '.fromLTRB(.zero, .zero, .zero, .zero)',
      '.all(.zero)',
    );
  }

  Future<void> test_equalConstantsWrittenDifferently_becomeAll() async {
    await assertBecomes(
      'const s = Styles(padding: .fromLTRB(Unit.zero, .zero, Unit.zero, .zero));\n',
      '.fromLTRB(Unit.zero, .zero, Unit.zero, .zero)',
      '.all(Unit.zero)',
    );
  }

  Future<void> test_equalGettersOnLiterals_becomeAll() async {
    await assertBecomes(
      'final s = Styles(padding: .fromLTRB(1.rem, 1.rem, 1.rem, 1.rem));\n',
      '.fromLTRB(1.rem, 1.rem, 1.rem, 1.rem)',
      '.all(1.rem)',
    );
  }

  Future<void> test_equalOppositeSides_becomeSymmetric() async {
    await assertBecomes(
      'final s = Styles(padding: .fromLTRB(2.px, .zero, 2.px, .zero));\n',
      '.fromLTRB(2.px, .zero, 2.px, .zero)',
      '.symmetric(vertical: .zero, horizontal: 2.px)',
    );
  }

  Future<void> test_parameters_becomeSymmetric() async {
    await assertBecomes(
      'Styles f(Unit x, Unit y) => Styles(padding: .fromLTRB(x, y, x, y));\n',
      '.fromLTRB(x, y, x, y)',
      '.symmetric(vertical: y, horizontal: x)',
    );
  }

  Future<void> test_differentSides_becomeOnlyWithEverySide() async {
    await assertBecomes(
      'final s = Styles(padding: .fromLTRB(.zero, 1.rem, .zero, .zero));\n',
      '.fromLTRB(.zero, 1.rem, .zero, .zero)',
      '.only(left: .zero, top: 1.rem, right: .zero, bottom: .zero)',
    );
  }

  Future<void> test_equalCallsWithEffects_becomeOnly() async {
    await assertBecomes(
      '''
Unit next() => 1.px;
final s = Styles(padding: .fromLTRB(next(), next(), next(), next()));
''',
      '.fromLTRB(next(), next(), next(), next())',
      '.only(left: next(), top: next(), right: next(), bottom: next())',
    );
  }

  Future<void> test_typeName_isKept() async {
    await assertBecomes(
      'const s = Spacing.fromLTRB(.zero, .zero, .zero, .zero);\n',
      'Spacing.fromLTRB(.zero, .zero, .zero, .zero)',
      'Spacing.all(.zero)',
    );
  }

  Future<void> test_typedef_isKept() async {
    await assertBecomes(
      'const s = Padding.fromLTRB(.zero, .zero, .zero, .zero);\n',
      'Padding.fromLTRB(.zero, .zero, .zero, .zero)',
      'Padding.all(.zero)',
    );
  }

  Future<void> test_unrelatedClassNamedSpacing_isKept() async {
    await assertNoDiagnostics('''
class Spacing {
  const Spacing.fromLTRB(int left, int top, int right, int bottom);
}

const s = Spacing.fromLTRB(1, 1, 1, 1);
''');
  }
}
