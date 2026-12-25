/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_package.dart';

void main() {
  final fixturePath = p.join(Directory.current.path, 'example');
  final fixtureLines = File(
    p.join(fixturePath, 'lib/scenarios/operators.dart'),
  ).readAsLinesSync();

  /// Returns the finding for the only fixture line that contains [code],
  /// searched within [container] when it is given.
  ({String name, int line}) declaredAt(
    String name,
    String code, {
    String? container,
  }) {
    final (start, end) =
        container?.let((container) {
          final start = fixtureLines.indexWhere(
            (line) => line.startsWith('class $container'),
          );
          return (
            start,
            fixtureLines.indexWhere((line) => line.startsWith('}'), start),
          );
        }) ??
        (0, fixtureLines.length);
    final lines = [
      for (final (i, line) in fixtureLines.indexed)
        if (i >= start && i < end && line.contains(code)) i + 1,
    ];
    check(lines, because: code).length.equals(1);
    return (name: name, line: lines.single);
  }

  Future<Set<({String name, int line})>> findUnused(
    List<String> include, {
    bool skipOverrides = true,
  }) async {
    final result = await Ciach(
      .new(
        rootPath: fixturePath,
        includeGlobs: include,
        skipOverrides: skipOverrides,
      ),
    ).run();
    return {
      for (final declaration in result.unused)
        (name: declaration.qualifiedName, line: declaration.line),
    };
  }

  const noneUsed = [
    '+(',
    '-(N',
    '-()',
    '*(',
    '/(',
    '%(',
    '~/(',
    '&(',
    '|(',
    '^(',
    '~()',
    '<<(',
    '>>(',
    '>>>(',
    '<(',
    '<=(',
    '>(',
    '>=(',
    '[](',
    '[]=(',
  ];

  Set<({String name, int line})> expected() => {
    for (final operator in noneUsed)
      declaredAt(
        'NoneUsed.${operator.substring(0, operator.indexOf('('))}',
        'operator $operator',
        container: 'NoneUsed',
      ),
    // Only the dead operators read the field.
    declaredAt('NoneUsed.value', 'final int value;', container: 'NoneUsed'),
    declaredAt('UnaryMinusOnly.-', 'UnaryMinusOnly operator -(UnaryMinusOnly'),
    declaredAt('Ordered.>', 'bool operator >(Ordered other)'),
    declaredAt('Shape.+', 'Shape operator +(Shape other);'),
    declaredAt('onlyFromDeadCode', 'onlyFromDeadCode() =>'),
    declaredAt('OnlyUsedFromDeadCode.*', 'OnlyUsedFromDeadCode operator *('),
  };

  test(
    'reports only the operators that no expression or relational pattern uses',
    () async {
      check(
        await findUnused(const [
          'lib/scenarios/operators.dart',
          'lib/scenarios/operators_uses.dart',
        ]),
      ).deepEquals(expected());
    },
  );

  test(
    'counts the uses of an operator in a file that is not scanned',
    () async {
      check(
        await findUnused(const ['lib/scenarios/operators.dart']),
      ).deepEquals(expected());
    },
  );

  test(
    'with `--also overrides`, reports an unused override of an operator but never `==`',
    () async {
      check(
        await findUnused(const [
          'lib/scenarios/operators.dart',
          'lib/scenarios/operators_uses.dart',
        ], skipOverrides: false),
      ).deepEquals({
        ...expected(),
        declaredAt('Square.+', 'Shape operator +(Shape other) =>'),
      });
    },
  );

  /// Returns the names that a scan reports in a package made of [library]
  /// in `lib/ops.dart`, [main] in `bin/main.dart` and [files] by path.
  Future<Set<String>> findUnusedIn({
    required String library,
    required String main,
    Map<String, String> files = const {},
    bool skipOverrides = true,
    bool includePublic = true,
    List<String> exportedPackages = const [],
  }) async {
    final root = writeTempPackage('ops', {
      'lib/ops.dart': library,
      'bin/main.dart': main,
      ...files,
    });
    final result = await Ciach(
      .new(
        rootPath: root.path,
        skipOverrides: skipOverrides,
        includePublic: includePublic,
        exportedPackages: exportedPackages,
      ),
    ).run();
    return result.unused.map((d) => d.qualifiedName).toSet();
  }

  test(
    'checks an operator whose name follows the `operator` keyword on the next line or after a comment',
    () async {
      // `dart format` would join the lines, so the fixture is written here.
      check(
        await findUnusedIn(
          library: '''
class Split {
  const Split();

  Split operator
  -(Split other) => this;
  Split operator /* divides */ /(Split other) => this;
  Split operator
  +(Split other) => this;
  Split operator *(Split other) => this;
}
''',
          main: '''
import 'package:ops/ops.dart';

void main() => print((const Split() + const Split()) / const Split());
''',
        ),
      ).deepEquals({'Split.-', 'Split.*'});
    },
  );

  test(
    'counts the index operators that `??=` on an index, a cascade and `?[]` use in another file',
    () async {
      check(
        await findUnusedIn(
          library: '''
class IfNullIndex {
  int? operator [](int index) => null;
  void operator []=(int index, int? value) {}
}

class CascadeIndex {
  int operator [](int index) => 0;
  void operator []=(int index, int value) {}
}

class NullAwareIndex {
  int operator [](int index) => 0;
}
''',
          main: '''
import 'package:ops/ops.dart';

NullAwareIndex? maybeIndex() => null;

void main() {
  final ifNull = IfNullIndex();
  ifNull[0] ??= 1;
  print(CascadeIndex()..[0] = 1);
  print(CascadeIndex()..[0]);
  print(maybeIndex()?[0]);
}
''',
        ),
      ).isEmpty;
    },
  );

  test(
    'counts a use through a class that inherits `+` from two interfaces for both of them',
    () async {
      check(
        await findUnusedIn(
          library: '''
abstract class Left {
  Left operator +(Left other);
  Left operator -(Left other);
}

abstract class Right {
  Left operator +(Left other);
}

abstract class Both implements Left, Right {}
''',
          main: '''
import 'package:ops/ops.dart';

void add(Both a, Both b) => print(a + b);

void types(Left left, Right right) => print([left, right]);

void main() => print([add, types]);
''',
        ),
      ).deepEquals({'Left.-'});
    },
  );

  /// `C` overrides the operators of `B`, which overrides those of `A`, and
  /// code uses `+` only through `B`.
  const chain = '''
class A {
  const A();

  A operator +(A other) => this;
  A operator -(A other) => this;
}

class B extends A {
  const B();

  @override
  A operator +(A other) => this;
  @override
  A operator -(A other) => this;
}

class C extends B {
  const C();

  @override
  A operator +(A other) => this;
  @override
  A operator -(A other) => this;
}
''';
  const chainUses = '''
import 'package:ops/ops.dart';

void main() => print([const B() + const A(), const C()]);
''';

  test(
    'counts a use through the middle class of an override chain for `A.+`, and reports the unused `A.-`',
    () async {
      check(
        await findUnusedIn(library: chain, main: chainUses),
      ).deepEquals({'A.-'});
    },
  );

  test(
    'with `--also overrides`, counts a use through the middle class of an override chain for every `+`, and reports every `-`',
    () async {
      check(
        await findUnusedIn(
          library: chain,
          main: chainUses,
          skipOverrides: false,
        ),
      ).deepEquals({'A.-', 'B.-', 'C.-'});
    },
  );

  test(
    "with `--also overrides`, never reports an operator that overrides one from the SDK through a class that doesn't declare it",
    () async {
      check(
        await findUnusedIn(
          library: '''
import 'dart:collection';

abstract class Middle extends ListBase<int> {}

class Leaf extends Middle {
  @override
  int length = 0;

  @override
  int operator [](int index) => index;

  @override
  void operator []=(int index, int value) {}
}
''',
          main: '''
import 'package:ops/ops.dart';

void main() => print(Leaf().length);
''',
          skipOverrides: false,
        ),
      ).isEmpty;
    },
  );

  /// `Public` is in the package's API, `_Private` is private, and `Hidden` is
  /// in a file that the package doesn't export. Each has an unused `+` and an
  /// unused method.
  const visibility = '''
import 'src/hidden.dart';

class Public {
  const Public();

  Public operator +(Public other) => this;
  void method() {}
}

class _Private {
  const _Private();

  _Private operator +(_Private other) => this;
  void method() {}
}

void useHidden() => print([const _Private(), const Hidden()]);
''';
  const visibilityFiles = {
    'lib/src/hidden.dart': '''
class Hidden {
  const Hidden();

  Hidden operator +(Hidden other) => this;
  void method() {}
}
''',
  };
  const visibilityUses = '''
import 'package:ops/ops.dart';

void main() {
  print(const Public());
  useHidden();
}
''';

  test(
    'with `exported-packages`, leaves out the operators of an exported class and reports the others, as it does methods',
    () async {
      check(
        await findUnusedIn(
          library: visibility,
          main: visibilityUses,
          files: visibilityFiles,
          exportedPackages: const ['**'],
        ),
      ).deepEquals({
        '_Private.+',
        '_Private.method',
        'Hidden.+',
        'Hidden.method',
      });
    },
  );

  test(
    'with `--no-public`, reports the operators of a private class that no public declaration exposes, as it reports its methods',
    () async {
      check(
        await findUnusedIn(
          library: visibility,
          main: visibilityUses,
          files: visibilityFiles,
          includePublic: false,
        ),
      ).deepEquals({'_Private.+', '_Private.method'});
    },
  );
}
