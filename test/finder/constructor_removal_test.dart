/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/dart_analyze.dart';
import '../support/temp_package.dart';

/// The unused constructors that `--remove` keeps because a field that stays
/// gets its value only from them.
void main() {
  /// Runs `--remove` on a package with the library [source], checks that the
  /// code still compiles, and returns the unused constructors.
  Future<List<UnusedDeclaration>> remove(
    String source, {
    bool transitive = true,
  }) async {
    final root = writeTempPackage('constructors', {
      // `new(…)` and primary constructors need Dart 3.13.
      'lib/a.dart': '// @dart=3.13\n$source',
    }).path;
    final unused = (await Ciach(
      .new(rootPath: root, transitive: transitive),
    ).run()).unused;

    removeDeclarations(unused, root);

    final analysis = await dartAnalyze(root);
    check('${analysis.stdout}\n${analysis.stderr}').doesNotContain('error - ');
    return unused.where((finding) => finding.kind == .constructor).toList();
  }

  Map<String, bool> keptByName(List<UnusedDeclaration> findings) => {
    for (final finding in findings)
      finding.qualifiedName: finding.removalBlocked,
  };

  /// A library with the class `C` for each of [members], named by its key and
  /// used only as a type, whose field `x` is read.
  String classesWith(Map<String, String> members) => [
    'typedef Whole = int;',
    'typedef Maybe = int?;',
    'class Base { int x = 1; }',
    for (final MapEntry(key: name, value: body) in members.entries)
      '${name.contains(' ') ? name : 'class $name'} { $body }',
    'void main() {',
    '  print(Base().x);',
    for (final name in members.keys.map(_className))
      '  print((null as $name?)?.x);',
    '}',
  ].join('\n');

  test('keeps the only constructor that sets a field without a value', () async {
    check(
      keptByName(
        await remove(
          classesWith({
            'Parameter': 'int x; Parameter(this.x);',
            'InitializerList': 'int x; InitializerList(int y) : x = y;',
            'Named': 'int x; Named.named(this.x);',
            'NoParameters': 'int x; NoParameters._() : x = 0;',
            'KeywordNew': 'int x; new(this.x);',
            'LastOfStatement':
                'int a = 1, b = 2, x; LastOfStatement(this.x) { print(a + b); }',
            'AfterMethod': 'void m() => print(1); int x; AfterMethod(this.x);',
            'Annotated': '@Deprecated("late") int x; Annotated(this.x);',
            'Final': 'final int? x; Final(this.x);',
            'AnnotatedFinal':
                '@pragma("a", const [1]) final int x; AnnotatedFinal(this.x);',
            'Alias': 'Whole x; Alias(this.x);',
            'Callback': 'int? Function() x; Callback(this.x);',
            'abstract class Abstract': 'int x; Abstract(this.x);',
            'class Generic<T>': 'T x; Generic(this.x);',
            'class Inherited extends Base':
                '@override var x; Inherited(this.x);',
          }),
        ),
      ),
    ).deepEquals({
      'Parameter.new': true,
      'InitializerList.new': true,
      'Named.named': true,
      'NoParameters._': true,
      'KeywordNew.new': true,
      'LastOfStatement.new': true,
      'AfterMethod.new': true,
      'Annotated.new': true,
      'Final.new': true,
      'AnnotatedFinal.new': true,
      'Alias.new': true,
      'Callback.new': true,
      'Abstract.new': true,
      'Generic.new': true,
      'Inherited.new': true,
    });
  });

  test('removes a constructor that no field needs', () async {
    check(
      keptByName(
        await remove(
          classesWith({
            'Nullable': 'int? x; Nullable(this.x);',
            'NullableAlias': 'Maybe x; NullableAlias(this.x);',
            'NullableCallback': 'int Function()? x; NullableCallback(this.x);',
            'class NullableGeneric<T>': 'T? x; NullableGeneric(this.x);',
            'Untyped': 'var x; Untyped(this.x);',
            'Dynamic': 'dynamic x; Dynamic(this.x);',
            'Late': 'late int x; Late(this.x);',
            'External': 'external int x; External();',
            'Initialized': 'int x = 1; Initialized(this.x);',
            'abstract class AbstractField': 'abstract int x; AbstractField();',
          }),
        ),
      ),
    ).deepEquals({
      'Nullable.new': false,
      'NullableAlias.new': false,
      'NullableCallback.new': false,
      'NullableGeneric.new': false,
      'Untyped.new': false,
      'Dynamic.new': false,
      'Late.new': false,
      'External.new': false,
      'Initialized.new': false,
      'AbstractField.new': false,
    });
  });

  test(
    'removes a constructor when another generative one stays, not when only a `factory` does',
    () async {
      check(
        keptByName(
          await remove('''
class Generative {
  int x;
  Generative(this.x);
  Generative.unused() : x = 0;
}

class Primary(int y) {
  int x;
  this : x = y;
  Primary.unused() : this(0);
}

class Factory {
  int x;
  Factory._(this.x);
  factory Factory() => Implementation();
}

class FinalFactory {
  final int x;
  FinalFactory._(this.x);
  factory FinalFactory() = Implementation;
}

class KeywordFactory {
  int x;
  new _(this.x);
  factory() => Implementation();
}

class Implementation implements Factory, FinalFactory, KeywordFactory {
  @override
  int x = 1;
}

void main() {
  print(Generative(1).x);
  print(Primary(1).x);
  print(Factory().x);
  print(FinalFactory().x);
  print(KeywordFactory().x);
}
'''),
        ),
      ).deepEquals({
        'Generative.unused': false,
        'Primary.unused': false,
        'Factory._': true,
        'FinalFactory._': true,
        'KeywordFactory._': true,
      });
    },
  );

  const partlyDead = '''
class AllDead {
  int x;
  int y;
  AllDead(this.x, this.y);
  int sum() => x + y;
}

class PartlyDead {
  int x;
  int y;
  int z;
  PartlyDead(this.x, this.y, this.z);
}

class Redirecting {
  int x;
  Redirecting(this.x);
  Redirecting.zero() : this(0);
}

void main() {
  print(null as AllDead?);
  print((null as PartlyDead?)?.y);
  print((null as PartlyDead?)?.z);
  print((null as Redirecting?)?.x);
}
''';

  test('removes a constructor together with the fields that it sets', () async {
    check(keptByName(await remove(partlyDead))).deepEquals({
      'AllDead.new': false,
      'PartlyDead.new': true,
      'Redirecting.zero': true,
    });
  });

  test(
    'keeps a constructor whose fields only it uses when the scan is not transitive',
    () async {
      check(keptByName(await remove(partlyDead, transitive: false))).deepEquals(
        {
          'AllDead.new': true,
          'PartlyDead.new': true,
          'Redirecting.zero': false,
        },
      );
    },
  );

  test(
    'removes a constructor and its field when only the override of a dead member reads the field',
    () async {
      check(
        keptByName(
          await remove('''
class Base {
  void m() {}
}

class Child extends Base {
  @override
  void m() => print((null as C?)?.x);
}

class C {
  int x;
  C(this.x);
}

void main() {
  Child();
  print(null as Base?);
  print(null as C?);
}
'''),
        ),
      ).deepEquals({'C.new': false});
    },
  );

  test('keeps what a kept constructor uses', () async {
    check(
      keptByName(
        await remove('''
enum Mode { a, b }

class Part {
  int y;
  Part(this.y);
}

class C {
  int x;
  C(this.x, Mode? mode, Part? part) {
    print(mode);
    print(part?.y);
  }
}

void main() => print((null as C?)?.x);
'''),
      ),
    ).deepEquals({'C.new': true, 'Part.new': true});
  });

  test('the hint names the fields to change', () async {
    final findings = await remove('''
class Several {
  int x;
  int y;
  int? z;
  Several(this.x, this.y, this.z);
}

class NoParameters {
  int x;
  NoParameters._() : x = 0;
}

void main() {
  final Several? several = null;
  print([several?.x, several?.y, several?.z]);
  print((null as NoParameters?)?.x);
}
''');
    String hint(String fields) =>
        'the class needs a constructor that sets $fields; give each such field '
        'an initializer or make it `late`, and `--remove` deletes this one';
    check({
      for (final finding in findings) finding.qualifiedName: finding.hint,
    }).deepEquals({
      'Several.new': hint('`x`, `y`'),
      'NoParameters._': hint('`x`'),
    });
  });
}

/// The name of the class that [declaration] starts, such as `C` for `C` and
/// for `abstract class C<T> extends B`.
String _className(String declaration) => RegExp(
  r'^(?:.*\bclass )?(?<name>\w+)',
).firstMatch(declaration)!.namedGroup('name')!;
