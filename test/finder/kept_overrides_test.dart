/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:test/scaffolding.dart';

import '../support/dart_analyze.dart';
import '../support/temp_package.dart';

void main() {
  /// Runs `--also overrides --remove` on a package with [source], checks that
  /// the code still compiles, and returns the hint of each finding that stays,
  /// and `null` for each one that goes.
  Future<Map<String, String?>> remove(
    String source, {
    Map<String, String> others = const {},
  }) async {
    final root = writeTempPackage('kept_overrides', {
      // Primary constructors need Dart 3.13.
      'lib/a.dart': '// @dart=3.13\n$source',
      ...others,
    }).path;
    final unused = (await Ciach(
      .new(rootPath: root, skipOverrides: false),
    ).run()).unused;

    removeDeclarations(unused, root);

    final analysis = await dartAnalyze(root);
    check(
      analysis.exitCode,
      because: '${analysis.stdout}\n${analysis.stderr}',
    ).equals(0);
    return {
      for (final finding in unused)
        finding.qualifiedName: finding.removalBlocked ? finding.hint : null,
    };
  }

  test(
    'keeps every override of a member that a declaring parameter overrides',
    () async {
      check(
        await remove('''
abstract class Base {
  int get x;
  int get removed;
}

class WithParameter(@override final int x) implements Base {
  @override
  int get removed => 1;
}

class WithField implements Base {
  @override
  final x = 1;
  @override
  final removed = 1;
}

class WithGetter implements Base {
  @override
  int get x => 1;
  @override
  int get removed => 1;
}

class Indirect extends WithGetter {
  @override
  int get x => 2;
}

void main() => print([WithParameter(1), WithField(), Indirect()]);
'''),
      ).deepEquals({
        'Base.x': Verdict.overriddenHint,
        'WithParameter.x': _declaringParameterHint,
        'WithField.x': Verdict.keptOverrideHint,
        'WithGetter.x': Verdict.keptOverrideHint,
        'Indirect.x': Verdict.keptOverrideHint,
        'Base.removed': null,
        'WithParameter.removed': null,
        'WithField.removed': null,
        'WithGetter.removed': null,
      });
    },
  );

  test(
    'keeps every override of a method that a `// ciach:ignore` override implements',
    () async {
      check(
        await remove('''
abstract class Base {
  void run();
}

class Ignored implements Base {
  // ciach:ignore
  @override
  void run() {}
}

class Other implements Base {
  @override
  void run() {}
}

void main() => print([Ignored(), Other()]);
'''),
      ).deepEquals({
        'Base.run': Verdict.overriddenHint,
        'Other.run': Verdict.keptOverrideHint,
      });
    },
  );

  test(
    'keeps an override of a member that a `// ciach:ignore` keeps, and its other overrides',
    () async {
      check(
        await remove('''
abstract class Base {
  // ciach:ignore
  void run();
  void removed();
}

class First implements Base {
  @override
  void run() {}
  @override
  void removed() {}
}

class Second implements Base {
  @override
  void run() {}
  @override
  void removed() {}
}

void main() => print([First(), Second()]);
'''),
      ).deepEquals({
        'First.run': Verdict.keptOverrideHint,
        'Second.run': Verdict.keptOverrideHint,
        'Base.removed': null,
        'First.removed': null,
        'Second.removed': null,
      });
    },
  );

  test('keeps an override of a declaring parameter', () async {
    check(
      await remove('''
class Base(final int x);

class Other implements Base {
  @override
  int get x => 2;
}

void main() => print([Base(1), Other()]);
'''),
    ).deepEquals({
      'Base.x': _declaringParameterHint,
      'Other.x': Verdict.keptOverrideHint,
    });
  });

  test(
    'removes a static member, or a private one of another library, with the name of a member that stays',
    () async {
      check(
        await remove(
          '''
// ignore_for_file: unused_element
import 'b.dart';

part 'c.dart';

class Base {
  static Base create() => Base();
  // ciach:ignore
  void _inPart() {}
}

class Child extends Base {
  static Child create() => Child();
}

class OfOther extends Other {
  void _start() {}
}

void main() => print([Base.create(), Child(), OfOther(), InPart()]);
''',
          others: {
            'lib/b.dart': '''
class Other {
  Other() {
    _start();
  }

  void _start() {}
}
''',
            'lib/c.dart': '''
// @dart=3.13
// ignore_for_file: unused_element
part of 'a.dart';

class InPart extends Base {
  @override
  void _inPart() {}
}
''',
          },
        ),
      ).deepEquals({
        'Child.create': null,
        'OfOther._start': null,
        'InPart._inPart': Verdict.keptOverrideHint,
      });
    },
  );
}

const _declaringParameterHint =
    'declaring parameter of the primary constructor — removing it changes the constructor signature at every call site';
