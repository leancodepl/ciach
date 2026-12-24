/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/test.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  group('the target of a redirecting factory in another library', () {
    Future<Set<String>> unused({Set<SymbolKind>? kinds}) async {
      final result = await runFinder(
        include: const ['lib/scenarios/redirecting_factories*.dart'],
        exclude: const [],
        kinds: kinds,
        transitive: true,
      );
      return result.unused.map((d) => d.qualifiedName).toSet();
    }

    test('is used, with its constructor and parameters', () async {
      expect(await unused(), {
        'RedirectingClass.dead',
        'DeadTarget',
        'NamedTarget.unused',
        'MixedInBase.other',
      });
    });

    test('is used when only classes are reported', () async {
      expect(await unused(kinds: const {.class$}), isEmpty);
    });
  });
}
