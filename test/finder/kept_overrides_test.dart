/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:test/test.dart';

import '../support/dart_analyze.dart';
import '../support/temp_package.dart';

void main() {
  /// Runs `--also overrides --remove` on a package with [source], checks that
  /// the code still compiles, and returns the hint of each finding that stays,
  /// and `null` for each one that goes.
  Future<Map<String, String?>> remove(String source) async {
    final root = writeTempPackage('kept_overrides', {
      // Primary constructors need Dart 3.13.
      'lib/a.dart': '// @dart=3.13\n$source',
    }).path;
    final unused = (await Ciach(
      .new(rootPath: root, skipOverrides: false),
    ).run()).unused;

    removeDeclarations(unused, root);

    final analysis = await dartAnalyze(root);
    expect(
      analysis.exitCode,
      0,
      reason: '${analysis.stdout}\n${analysis.stderr}',
    );
    return {
      for (final finding in unused)
        finding.qualifiedName: finding.removalBlocked ? finding.hint : null,
    };
  }

  test(
    'keeps every override of a member that a declaring parameter overrides',
    () async {
      expect(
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
        {
          'Base.x': Verdict.overriddenHint,
          'WithParameter.x': isNotNull,
          'WithField.x': Verdict.keptOverrideHint,
          'WithGetter.x': isNotNull,
          'Indirect.x': Verdict.keptOverrideHint,
          'Base.removed': null,
          'WithParameter.removed': null,
          'WithField.removed': null,
          'WithGetter.removed': null,
        },
      );
    },
  );

  test(
    'keeps every override of a method that a `// ciach:ignore` override implements',
    () async {
      expect(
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
        {
          'Base.run': Verdict.overriddenHint,
          'Other.run': Verdict.keptOverrideHint,
        },
      );
    },
  );

  test(
    'keeps an override of a member that a `// ciach:ignore` keeps, and its other overrides',
    () async {
      expect(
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
        {
          'First.run': Verdict.keptOverrideHint,
          'Second.run': Verdict.keptOverrideHint,
          'Base.removed': null,
          'First.removed': null,
          'Second.removed': null,
        },
      );
    },
  );

  test('keeps an override of a declaring parameter', () async {
    expect(
      await remove('''
class Base(final int x);

class Other implements Base {
  @override
  int get x => 2;
}

void main() => print([Base(1), Other()]);
'''),
      {'Base.x': isNotNull, 'Other.x': Verdict.keptOverrideHint},
    );
  });
}
