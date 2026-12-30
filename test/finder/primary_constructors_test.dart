/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/find_unused.dart';
import '../support/temp_package.dart';

void main() {
  setUpAll(resolveExample);

  test(
    "reports exactly the fixture's dead declarations, and the declaring parameters as report-only",
    () async {
      const declaringParameter =
          'declaring parameter of the primary constructor — removing it '
          'changes the constructor signature at every call site';
      final result = await runFinder(
        include: ['lib/scenarios/primary_constructors.dart'],
      );

      // The server reports the body part `this : assert(…);` of `Delta` as a
      // constructor named `this`, which is never a finding.
      check([
        for (final d in result.unused)
          (d.qualifiedName, d.kind, d.removalBlocked, d.hint),
      ]).deepEquals([
        ('Suit.spades', SymbolKind.enumMember, false, null),
        // Reported without the declarations in its header.
        ('DeadPoint', SymbolKind.class$, false, null),
        // Abbreviated `new` and `factory` constructors.
        ('Registry.deadNamed', SymbolKind.constructor, false, null),
        ('Registry.deadFactory', SymbolKind.constructor, false, null),
        ('Registry.deadRedirect', SymbolKind.constructor, false, null),
        ('Registry.deadCounter', SymbolKind.field, false, null),
        // Declaring parameters: positional, named, optional positional. The
        // brackets of a parameter group must not be taken for the body.
        ('Endpoint.port', SymbolKind.field, true, declaringParameter),
        ('Chip.badge', SymbolKind.field, true, declaringParameter),
        ('Ranged.high', SymbolKind.field, true, declaringParameter),
        ('Secret.seed', SymbolKind.field, true, declaringParameter),
        // The fixture's own entry points, called by nothing in the scan.
        ('usePrimaryConstructors', SymbolKind.function, false, null),
        ('useSecretType', SymbolKind.function, false, null),
      ]);
    },
  );

  test('a primary constructor asked for on its own is report-only', () async {
    // Without class candidates to absorb it, a dead class's header constructor
    // is reported on its own.
    final result = await runFinder(
      include: ['lib/scenarios/primary_constructors.dart'],
      kinds: const {.constructor},
    );

    check(findByQualified(result, 'DeadPoint.new')).isNotNull()
      ..removalBlocked.isTrue
      ..hint.isNotNull().contains('primary constructor');
    check(result.unused).qualifiedNames
      ..doesNotContain('Point.new')
      // A query at the header resolves to the class, so `Secret._` inherits the
      // references of a class that is still used as a type.
      ..doesNotContain('Secret._');
  });

  group('a superclass constructor that a primary constructor calls', () {
    test('is used, also without `super(…)`', () async {
      final result = await runFinder(
        include: ['lib/scenarios/primary_constructors_su*.dart'],
      );

      check(result.unused).qualifiedNames.deepEquals([
        'DeadSubclass',
        'usePrimaryConstructorSubclasses',
        'ImplicitCallBase.uncalled',
        'NamedSuperCallBase.new',
      ]);
    });

    test('is unused when only a dead subclass calls it', () async {
      final result = await findUnusedIn(
        library: '''
// @dart=3.13
class Base {
  Base() {
    print('called');
  }
  static void run() {}
}
class Dead() extends Base;
''',
        main: '''
import 'package:ops/ops.dart';

void main() => Base.run();
''',
        transitive: true,
      );

      check(result).unorderedEquals({'Dead', 'Base.new'});
    });

    test('still runs after `--remove`', () async {
      final root = writeTempPackage('pkg', {
        'lib/bases.dart': '''
class Implicit {
  Implicit() {
    print('Implicit');
  }
}
class WithNamed {
  WithNamed() {
    print('WithNamed');
  }
  WithNamed.other(int x) {
    print(x);
  }
  WithNamed.unused();
}
class BodyPart {
  BodyPart() {
    print('BodyPart');
  }
}
class SuperParameter {
  SuperParameter(int x) {
    print(x);
  }
}
''',
        'bin/main.dart': '''
// @dart=3.13
import 'package:pkg/bases.dart';

class A() extends Implicit {}
class B() extends WithNamed {}
class C(int x) extends BodyPart {
  this : assert(x > 0);
}
class D(super.x) extends SuperParameter {}

void main() => print([A(), B(), C(1), D(1), WithNamed.other(2)]);
''',
      }).path;
      Future<ProcessResult> runMain() => Process.run(
        Platform.resolvedExecutable,
        [p.join(root, 'bin', 'main.dart')],
      );
      final before = await runMain();
      checkProcess(before).exitCode.equals(0);

      final result = await Ciach(.new(rootPath: root)).run();
      removeDeclarations(result.unused, root);

      check(result.unused).qualifiedNames.deepEquals(['WithNamed.unused']);
      checkProcess(await runMain())
        ..exitCode.equals(0)
        ..stdout.equals(before.stdout as String);
    });
  });
}
