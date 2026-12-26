import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/findings_in_source.dart';
import '../support/package_removal.dart';
import '../support/temp_dir.dart';

void main() {
  /// Returns the removal of the first [code] in [source], or of [cut], that
  /// goes with a finding.
  CoupledRemoval coupled(
    String source,
    String code, {
    SymbolKind kind = .field,
    String? cut,
  }) {
    final range = rangeOf(source, code);
    return (
      filePath: 'lib.dart',
      kind: kind,
      range: range,
      fullRange: range,
      cut: cut?.let((cut) => rangeOf(source, cut)),
    );
  }

  test('removes a top-level function along with its doc comment', () {
    const source = '''
void kept() {}

/// Never referenced.
void danglingFunction() {}

void alsoKept() {}
''';
    check(
      removeFrom(source, [
        findingOf(
          source,
          'void danglingFunction() {}',
          doc: '/// Never referenced.',
        ),
      ]),
    ).equals('''
void kept() {}


void alsoKept() {}
''');
  });

  test(
    'removes a declaration at the start or the end of a line or of the file',
    () {
      const expected = {
        (source: 'void a() {}\nvoid b() {}\n', removed: 'void a() {}'):
            'void b() {}\n',
        (source: 'void a() {} void b() {}', removed: 'void b() {}'):
            'void a() {} ',
        (source: 'void a() {}\nvoid b() {}', removed: 'void b() {}'):
            'void a() {}\n',
      };
      check({
        for (final (:source, :removed) in expected.keys)
          (source: source, removed: removed): removeFrom(source, [
            findingOf(source, removed),
          ]),
      }).deepEquals(expected);
    },
  );

  group('a field or variable', () {
    test('deletes its cut, extended to whole lines', () {
      const source = '''
class C {
  /// Doc.
  final int _unusedField = 0;

  void method() {}
}
''';
      check(
        removeFrom(source, [
          findingOf(
            source,
            '_unusedField = 0',
            kind: .variable,
            cut: '/// Doc.\n  final int _unusedField = 0;',
          ),
        ]),
      ).equals('''
class C {

  void method() {}
}
''');
    });

    test('deletes only its cut when the statement keeps other variables', () {
      const source = 'int a = 1, b = 2, c = 3;\n';
      check(
        removeFrom(source, [
          findingOf(source, 'b = 2', kind: .variable, cut: 'b = 2, '),
        ]),
      ).equals('int a = 1, c = 3;\n');
    });

    test('stays when it has no cut', () {
      const source = 'int a = 1, b = 2;\n';
      check(
        removeFrom(source, [findingOf(source, 'a = 1', kind: .variable)]),
      ).equals(source);
    });
  });

  test('removes a class and its member once when both are unused', () {
    const member = '''
  /// Never referenced.
  void orphanMethod() {}
''';
    const code = 'class UnusedClass {\n$member}';
    const source =
        '''
class Kept {}

/// Never referenced.
$code

class AlsoKept {}
''';
    check(
      removeFrom(source, [
        findingOf(source, code, kind: .class$, doc: '/// Never referenced.'),
        findingOf(
          source,
          'void orphanMethod() {}',
          kind: .method,
          doc: '/// Never referenced.',
        ),
      ]),
    ).equals('''
class Kept {}


class AlsoKept {}
''');
  });

  test('a variable both reported and coupled is removed once', () {
    // `right` is a finding, and is also coupled to the dead member it
    // overrides; `left` is coupled too. All three entries have the whole
    // statement as their cut.
    const statement = 'final int left = 1, right = 2;';
    const source =
        '''
class Pair {
  $statement
}
''';
    check(
      removeFrom(source, [
        findingOf(
          source,
          'right = 2',
          kind: .field,
          cut: statement,
          coupledRemovals: [
            coupled(source, 'right = 2', cut: statement),
            coupled(source, 'left = 1', cut: statement),
          ],
        ),
      ]),
    ).equals('''
class Pair {
}
''');
  });

  test('a coupled field leaves a live one in its statement', () {
    const source = '''
abstract class Halved {
  int get dead;
}

class Mixed implements Halved {
  final int dead = 1, live = 2;
}
''';
    check(
      removeFrom(source, [
        findingOf(
          source,
          'int get dead;',
          kind: .property,
          coupledRemovals: [coupled(source, 'dead = 1', cut: 'dead = 1, ')],
        ),
      ]),
    ).equals('''
abstract class Halved {
}

class Mixed implements Halved {
  final int live = 2;
}
''');
  });

  test('removing nothing leaves the file untouched', () {
    const source = 'void kept() {}\n';
    check(removeFrom(source, const [])).equals(source);
  });

  test('a dead widget takes its coupled `State` class with it', () {
    const widget = '''
class DeadWidget {
  const DeadWidget();

  State<DeadWidget> createState() => _DeadWidgetState();
}''';
    const state = 'class _DeadWidgetState extends State<DeadWidget> {}';
    const source =
        '''
$widget

$state

class Kept {}
''';
    check(
      removeFrom(source, [
        findingOf(
          source,
          widget,
          kind: .class$,
          coupledRemovals: [coupled(source, state, kind: .class$)],
        ),
      ]),
    ).equals('''


class Kept {}
''');
  });

  test(
    'a report-only class with coupled code, enum value and constructor stay',
    () {
      const source = '''
sealed class S {}

class Kept extends S {}

class Dead extends S {}

String describe(S s) => switch (s) {
  Kept() => 'kept',
  Dead() => 'dead',
};

enum Status {
  only,
}

class Holder {
  const Holder(this.label);

  final String label;
}
''';
      check(
        removeFrom(source, [
          findingOf(
            source,
            'class Dead extends S {}',
            kind: .class$,
            removalBlocked: true,
            coupledRemovals: [
              coupled(source, "Dead() => 'dead',\n", kind: .class$),
            ],
          ),
          findingOf(
            source,
            'only',
            kind: .enum$,
            isEnumValue: true,
            removalBlocked: true,
          ),
          findingOf(
            source,
            'const Holder(this.label);',
            kind: .constructor,
            removalBlocked: true,
          ),
        ]),
      ).equals(source);
    },
  );

  test(
    'removes a dead class declared with a primary constructor and a `;` body',
    () {
      const source = '''
class Kept(var int x);

/// Never referenced.
class DeadPoint(var int x, var int y);

int useKept() => Kept(1).x;
''';
      check(
        removeFrom(source, [
          findingOf(
            source,
            'class DeadPoint(var int x, var int y);',
            kind: .class$,
            doc: '/// Never referenced.',
          ),
        ]),
      ).equals('''
class Kept(var int x);


int useKept() => Kept(1).x;
''');
    },
  );

  test(
    'removes an abbreviated `new`/`factory` constructor from a class body',
    () {
      const source = '''
class Registry {
  new() : tag = null;

  /// Never invoked.
  new deadNamed() : tag = null;

  /// Never invoked either.
  factory deadRedirect() = Registry;

  final String? tag;
}
''';
      check(
        removeFrom(source, [
          // The server leaves the `;` out of the range.
          findingOf(
            source,
            'new deadNamed() : tag = null',
            kind: .constructor,
            doc: '/// Never invoked.',
          ),
          findingOf(
            source,
            'factory deadRedirect() = Registry',
            kind: .constructor,
            doc: '/// Never invoked either.',
          ),
        ]),
      ).equals('''
class Registry {
  new() : tag = null;



  final String? tag;
}
''');
    },
  );

  test('a file it cannot rewrite stops it, naming what it already rewrote', () {
    const source = 'void a() {}\nvoid b() {}\n';
    final tempDir = createTempDir()..write('lib.dart', source);
    // A directory where the next file should be: reading it fails.
    Directory(p.join(tempDir.path, 'other.dart')).createSync();

    check(
        () => removeDeclarations([
          findingOf(source, 'void a() {}'),
          findingOf(source, 'void a() {}', filePath: 'other.dart'),
        ], tempDir.path),
      ).throws<RemovalException>()
      ..has('filePath', (e) => e.filePath).equals('other.dart')
      ..has('changedFiles', (e) => e.changedFiles).deepEquals(['lib.dart']);
    check(
      File(p.join(tempDir.path, 'lib.dart')).readAsStringSync(),
    ).equals('void b() {}\n');
  });

  test('removes the comment at the end of a removed declaration', () {
    const source = '''
class C {
  void _a() {} // ignore: unused_element
  void _b() {} // cspell:disable-next-line
  void kept() {}
  int b() => 1; int c() => 2; // About both.
}
''';
    check(
      removeFrom(source, [
        for (final code in ['void _a() {}', 'void _b() {}', 'int b() => 1'])
          findingOf(source, code),
      ]),
    ).equals('''
class C {
  void kept() {}
 int c() => 2; // About both.
}
''');
  });

  test('keeps a tool directive at the end of a removed declaration', () {
    const source = '''
class C {
  void _a() {} // coverage:ignore-start
  void kept() {}
  // coverage:ignore-end
}
''';
    check(removeFrom(source, [findingOf(source, 'void _a() {}')])).equals('''
class C {
 // coverage:ignore-start
  void kept() {}
  // coverage:ignore-end
}
''');
  });
}
