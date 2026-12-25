/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/unnecessary_type_argument.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/flags.dart';
import 'support/let.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(UnnecessaryTypeArgumentLetTest);
  });
}

/// The `let` extension and a class to create with dot shorthands.
const _prelude =
    '''
${letImport}class Location {
  Location(this.line);
  Location.start() : line = 0;
  static Location at(int line) => Location(line);
  static Location first = Location(0);
  final int line;
}

''';

@reflectiveTest
class UnnecessaryTypeArgumentLetTest() extends FixTest {
  @override
  void setUp() {
    rule = UnnecessaryTypeArgument();
    super.setUp();
    addLetPackage();
  }

  @override
  FixProducer get fix => RemoveTypeArgument.new;

  /// Checks that each `<Location>` in [code], after [_prelude], is flagged,
  /// and that the fix removes it.
  Future<void> assertRemovesTypeArguments(String code) async {
    const flagged = '<Location>';
    final source = '$_prelude$code';
    final count = flagged.allMatches(source).length;
    await assertFlagsAll(source, .filled(count, flagged));
    await assertFix(source, source.replaceAll(flagged, ''));
  }

  Future<void> test_eachKindOfDotShorthand() async {
    await assertRemovesTypeArguments('''
Location? f(int? n) => n?.let<Location>((n) => .new(n));
Location? g(int? n) => n?.let<Location>((n) => .at(n));
Location? h(int? n) => n?.let<Location>((n) => .first);
Location i(int n) => n.let<Location>((n) => .start());
''');
  }

  Future<void> test_messageNamesTheTypeArgument() async {
    await assertFlags(
      '''
${_prelude}Location? f(int? n) => n?.let<Location>((n) => .new(n));
''',
      '<Location>',
      messageContainsAll: ["'<Location>'"],
      correctionContains: "'<Location>'",
    );
  }

  Future<void> test_eachContext() async {
    await assertRemovesTypeArguments('''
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
''');
  }

  Future<void> test_eachKindOfVariable() async {
    await assertRemovesTypeArguments('''
Location? topLevel = 1.let<Location>((n) => .new(n));
void f(int n, int? m) {
  final Location? finalLocal = n.let<Location>((n) => .new(n));
  Location? nullAware = m?.let<Location>((n) => .new(n));
  Location nonNullable = n.let<Location>((n) => .new(n));
  print([finalLocal?.line, nullAware?.line, nonNullable.line]);
}
''');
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
    await assertRemovesTypeArguments('''
Location? f(int? n) => n?.let<Location>((n) => Location(n));
Location? g(int? n) => n?.let<Location>((n) => .new(n).let((l) => l));
Location? h(int? n) => n?.let<Location>((n) {
  return Location(n);
});
Location? i(int? n, Location Function(int) create) =>
    n?.let<Location>(create);
''');
  }

  /// This `let` is a copy of the one in ciach, declared in another library.
  /// The lint doesn't read the body of a function to see whether it uses `R`,
  /// which would be `Location?` without `<Location>`. It makes an exception
  /// only for the `let` in ciach's own library.
  Future<void> test_letFromAnotherLibraryIsNotFlagged() async {
    await assertNoDiagnostics('''
${letExtension}class Location {
  Location(this.line);
  final int line;
}
Location? f(int? n) => n?.let<Location>((n) => .new(n));
''');
  }
}
