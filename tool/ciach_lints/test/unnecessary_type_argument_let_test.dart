/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/unnecessary_type_argument.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(UnnecessaryTypeArgumentLetTest);
  });
}

/// The `let` extension and a class to create with dot shorthands.
const _prelude = '''
import 'package:ciach/src/util/extensions.dart';

class Location {
  Location(this.line);
  Location.start() : line = 0;
  static Location at(int line) => Location(line);
  static Location first = Location(0);
  final int line;
}

''';

@reflectiveTest
class UnnecessaryTypeArgumentLetTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = UnnecessaryTypeArgument();
    super.setUp();
    newPackage('ciach').addFile('lib/src/util/extensions.dart', '''
extension Let<T extends Object> on T {
  R let<R>(R Function(T it) transform) => transform(this);
}
''');
    writeTestPackageConfig2();
  }

  /// Checks that `$_prelude$code` gets one diagnostic on each `<Location>`
  /// in it, and that the fix turns it into `$_prelude$fixed`, which compiles
  /// with no diagnostics.
  Future<void> assertRewrites(String code, {required String fixed}) async {
    final source = '$_prelude$code';
    const flagged = '<Location>';
    await assertDiagnostics(source, [
      for (final match in flagged.allMatches(source))
        lint(match.start, flagged.length),
    ]);
    check(
      await applyFixes(
        source,
        UnnecessaryTypeArgument.code,
        RemoveTypeArgument.new,
      ),
    ).equals('$_prelude$fixed');
    final file = newFile('$testPackageLibPath/fixed.dart', '$_prelude$fixed');
    check((await resolveFile(file.path)).diagnostics).isEmpty;
  }

  Future<void> test_eachKindOfDotShorthand() async {
    await assertRewrites(
      '''
Location? f(int? n) => n?.let<Location>((n) => .new(n));
Location? g(int? n) => n?.let<Location>((n) => .at(n));
Location? h(int? n) => n?.let<Location>((n) => .first);
Location i(int n) => n.let<Location>((n) => .start());
''',
      fixed: '''
Location? f(int? n) => n?.let((n) => .new(n));
Location? g(int? n) => n?.let((n) => .at(n));
Location? h(int? n) => n?.let((n) => .first);
Location i(int n) => n.let((n) => .start());
''',
    );
  }

  Future<void> test_messageNamesTheTypeArgument() async {
    const source =
        '''
${_prelude}Location? f(int? n) => n?.let<Location>((n) => .new(n));
''';
    await assertDiagnostics(source, [
      lint(
        source.indexOf('<Location>'),
        10,
        messageContainsAll: ["'<Location>'"],
        correctionContains: "'<Location>'",
      ),
    ]);
  }

  Future<void> test_eachContext() async {
    await assertRewrites(
      '''
class Lines {
  Location? first(int? n) => n?.let<Location>((n) => .new(n));
  Location? get last => 1.let<Location>((n) => .new(n));
}
Location? f(int? n) {
  return n?.let<Location>((n) => .new(n));
}
void g(int? n, void Function(Location?, {Location? named}) use) {
  Location? local(int? n) => n?.let<Location>((n) => .new(n));
  final Location? declared = n?.let<Location>((n) => .new(n));
  use(n?.let<Location>((n) => .new(n)));
  use(null, named: n?.let<Location>((n) => .new(n)));
  print([local, declared]);
}
void h(int? n, List<Location?> list) {
  list.add(n?.let<Location>((n) => .new(n)));
}
''',
      fixed: '''
class Lines {
  Location? first(int? n) => n?.let((n) => .new(n));
  Location? get last => 1.let((n) => .new(n));
}
Location? f(int? n) {
  return n?.let((n) => .new(n));
}
void g(int? n, void Function(Location?, {Location? named}) use) {
  Location? local(int? n) => n?.let((n) => .new(n));
  final Location? declared = n?.let((n) => .new(n));
  use(n?.let((n) => .new(n)));
  use(null, named: n?.let((n) => .new(n)));
  print([local, declared]);
}
void h(int? n, List<Location?> list) {
  list.add(n?.let((n) => .new(n)));
}
''',
    );
  }

  Future<void> test_eachKindOfVariable() async {
    await assertRewrites(
      '''
Location? topLevel = 1.let<Location>((n) => .new(n));
void f(int n, int? m) {
  final Location? finalLocal = n.let<Location>((n) => .new(n));
  Location? nullAware = m?.let<Location>((n) => .new(n));
  Location nonNullable = n.let<Location>((n) => .new(n));
  print([finalLocal?.line, nullAware?.line, nonNullable.line]);
}
''',
      fixed: '''
Location? topLevel = 1.let((n) => .new(n));
void f(int n, int? m) {
  final Location? finalLocal = n.let((n) => .new(n));
  Location? nullAware = m?.let((n) => .new(n));
  Location nonNullable = n.let((n) => .new(n));
  print([finalLocal?.line, nullAware?.line, nonNullable.line]);
}
''',
    );
  }

  /// `location.line` compiles because `let<Location>` returns a `Location`.
  /// Without `<Location>`, `let` would return a `Location?`, and the code
  /// would need `location?.line`.
  Future<void> test_letThatPromotesALocalVariableIsNotFlagged() async {
    await assertNoDiagnostics('''
${_prelude}int f(int n) {
  Location? location = n.let<Location>((n) => .new(n));
  return location.line;
}
''');
  }

  Future<void> test_letWithoutContextTypeIsNotFlagged() async {
    await assertNoDiagnostics('''
${_prelude}void f(int? n) {
  final location = n?.let<Location>((n) => .new(n));
  print(location);
  print(n?.let<Location>((n) => .new(n)));
  final closure = () => n?.let<Location>((n) => .new(n));
  print(closure);
}
T? pick<T>(T? value) => value;
Location? g(int? n) => pick(n?.let<Location>((n) => .new(n)));
''');
  }

  Future<void> test_otherContextTypeIsNotFlagged() async {
    await assertNoDiagnostics('''
${_prelude}Object? f(int? n) => n?.let<Location>((n) => .new(n));
Future<Location?> g(int? n) async => n?.let<Location>((n) => .new(n));
''');
  }

  Future<void> test_eachKindOfFunction() async {
    await assertRewrites(
      '''
Location? f(int? n) => n?.let<Location>((n) => Location(n));
Location? g(int? n) => n?.let<Location>((n) => .new(n).let((l) => l));
Location? h(int? n) => n?.let<Location>((n) {
  return Location(n);
});
Location? i(int? n, Location Function(int) create) =>
    n?.let<Location>(create);
''',
      fixed: '''
Location? f(int? n) => n?.let((n) => Location(n));
Location? g(int? n) => n?.let((n) => .new(n).let((l) => l));
Location? h(int? n) => n?.let((n) {
  return Location(n);
});
Location? i(int? n, Location Function(int) create) =>
    n?.let(create);
''',
    );
  }

  /// This `let` is a copy of the one in ciach, declared in another library.
  /// The lint doesn't read the body of a function to see whether it uses `R`,
  /// which would be `Location?` without `<Location>`. It makes an exception
  /// only for the `let` in ciach's own library.
  Future<void> test_letFromAnotherLibraryIsNotFlagged() async {
    await assertNoDiagnostics('''
extension Let<T extends Object> on T {
  R let<R>(R Function(T it) transform) => transform(this);
}
class Location {
  Location(this.line);
  final int line;
}
Location? f(int? n) => n?.let<Location>((n) => .new(n));
''');
  }
}
