/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/find_unused.dart';

void main() {
  setUpAll(resolveExample);

  test(
    'a constructor is used when code calls it through a mixin application class of its class',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/mixin_applications*.dart'],
        exclude: const [],
      );

      check(result.unused)
        ..qualifiedNames.unorderedEquals({
          'SuperCallBase.uncalled',
          'NamedCallBase.new',
          'UncalledBase.new',
          'UncalledMixinApplication',
          'UncalledSubclass.new',
        })
        // Its superclass needs an argument.
        ..has(
          'blocked',
          (ds) => ds.where((d) => d.removalBlocked),
        ).qualifiedNames.deepEquals(['UncalledSubclass.new']);
    },
  );

  test(
    'a constructor is used through a mixin application class after an interpolation with the raw string of a backslash',
    () async {
      check(
        await findUnusedIn(
          library: r'''
String clean(String s) {
  if (s.contains('b')) {
    return '${s.replaceAll(r'\', '/')}';
  } else if (s.startsWith('/*')) {
    return '';
  }
  return s;
}

mixin M {}

class Base {
  Base();
  Base.of(this.x);
  int x = 0;
}

class Mix = Base with M;

int useBase() => Base.of(1).x;
''',
          main: '''
import 'package:ops/ops.dart';

void main() => print([clean('a'), Mix().x, useBase()]);
''',
        ),
      ).isEmpty;
    },
  );
}
