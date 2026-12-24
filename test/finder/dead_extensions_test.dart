/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/test.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  group('an unnamed extension and its members', () {
    const fixture = ['lib/scenarios/unnamed_extensions.dart'];
    const unused = [
      'sextupled',
      'isSmall',
      'ignored',
      'seven',
      'third',
      'extension on String',
      'extension on Duration',
      'extension on Duration',
      'hasNoQuery',
      'hasNoFragment',
    ];

    test('are reported as private', () async {
      final result = await runFinder(include: fixture, exclude: const []);
      expect(
        [for (final d in result.unused) (d.qualifiedName, d.isPrivate)],
        [for (final name in unused) (name, true)],
      );
    });

    test('are reported with `--no-public`', () async {
      final result = await runFinder(
        includePublic: false,
        include: fixture,
        exclude: const [],
      );
      expect(result.unused.map((d) => d.qualifiedName), unused);
    });

    test(
      'unnamed extensions on one type are reported whole only when every member of each is dead',
      () async {
        final result = await runFinder(include: fixture, exclude: const []);
        expect(
          [
            for (final d in result.unused)
              if (d.line >= 50) (d.qualifiedName, d.line),
          ],
          [
            ('extension on Duration', 50),
            ('extension on Duration', 55),
            ('hasNoQuery', 64),
            ('hasNoFragment', 71),
          ],
        );
      },
    );

    test('are reported in a library of an exported package', () async {
      final result = await runFinder(
        exportedPackages: const ['**'],
        include: fixture,
        exclude: const [],
      );
      expect(result.unused.map((d) => d.qualifiedName), unused);
    });
  });

  test(
    'an extension that only doc comments mention is doc-only unless a member is used',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/doc_only_extensions.dart'],
        exclude: const [],
      );

      expect(result.docOnly.map((d) => d.qualifiedName), [
        'LinkedWithDeadMembers',
        'LinkedWithLinkedMember',
        'LinkedWithLinkedMember.linked',
        'LinkedEmpty',
        'LinkedNamesake.LinkedWithUse',
      ]);
      expect(result.unused.map((d) => d.qualifiedName), [
        'LinkedWithUse.stale',
        'LinkedWithDeadMembers.first',
        'LinkedWithDeadMembers.second',
        'useLinkedExtensions',
      ]);
    },
  );

  const extensionFixture = [
    'lib/scenarios/extensions_emptied.dart',
    'lib/scenarios/extensions_emptied_uses.dart',
  ];

  group('dead extensions', () {
    Future<FinderResult> runExtensions() =>
        runFinder(include: extensionFixture, exclude: const []);

    Future<Set<String>> byKind(SymbolKind kind) async => (await runFinder(
      include: extensionFixture,
      exclude: const [],
      kinds: {kind},
    )).unused.map((d) => d.qualifiedName).toSet();

    test("reports exactly the fixture's dead declarations", () async {
      final result = await runExtensions();
      expect(result.unused.map((d) => d.qualifiedName).toSet(), {
        'DeadHelpers',
        'LiveHelpers.stale',
        'extension on String',
        'ShownHelpers.shownButUnused',
        'Hollow',
        'extension on List<T>',
        'extension on T',
        'DeadMeters',
        'SelfMeters',
        'useEmptiedExtensions',
      });
    });

    test(
      'an extension whose every member is dead is reported as the extension, not its members',
      () async {
        final result = await runExtensions();
        final decl = findByQualified(result, 'DeadHelpers');
        expect(decl, isNotNull, reason: 'nothing calls either member');
        expect(decl!.kind, SymbolKind.namespace);
        expect(decl.kind.label, 'extension');
        expect(decl.removalBlocked, isFalse);
        expect(findByQualified(result, 'DeadHelpers.first'), isNull);
        expect(findByQualified(result, 'DeadHelpers.second'), isNull);
      },
    );

    test(
      'an extension with a live member is never reported, even though nothing names it',
      () async {
        final result = await runExtensions();
        expect(findByQualified(result, 'LiveHelpers'), isNull);
        final stale = findByQualified(result, 'LiveHelpers.stale');
        expect(stale, isNotNull);
        expect(stale!.kind, SymbolKind.method);
      },
    );

    test(
      'an unnamed extension is reported whole as `extension on <type>`, its members unqualified',
      () async {
        final result = await runExtensions();
        final decl = findByQualified(result, 'extension on String');
        expect(decl, isNotNull);
        expect(decl!.kind, SymbolKind.namespace);
        expect(decl.column, 1);
        expect(findByQualified(result, 'shoutedOnce'), isNull);
        expect(
          findByQualified(result, 'extension on String.shoutedOnce'),
          isNull,
        );
      },
    );

    test(
      'an extension named in a `show` stays; only its dead member is reported',
      () async {
        final result = await runExtensions();
        expect(findByQualified(result, 'ShownHelpers'), isNull);
        expect(
          findByQualified(result, 'ShownHelpers.shownButUnused'),
          isNotNull,
        );
      },
    );

    test('an extension with no members and no references is dead', () async {
      final result = await runExtensions();
      expect(findByQualified(result, 'Hollow'), isNotNull);
    });

    test(
      'an unnamed extension is found when its type parameters stand where a name would',
      () async {
        final result = await runExtensions();
        for (final qualified in const [
          'extension on List<T>',
          'extension on T',
        ]) {
          final decl = findByQualified(result, qualified);
          expect(decl, isNotNull, reason: '$qualified is dead');
          expect(decl!.kind, SymbolKind.namespace);
          expect(decl.column, 1);
        }
        // Reported whole, so the members are not findings of their own.
        expect(findByQualified(result, 'firstOrNothing'), isNull);
        expect(findByQualified(result, 'deadNested'), isNull);
      },
    );

    test(
      'an extension type that nothing names is reported without its members, like an unused class',
      () async {
        final result = await runExtensions();
        final decl = findByQualified(result, 'DeadMeters');
        expect(decl, isNotNull);
        expect(decl!.kind, SymbolKind.struct);
        expect(decl.kind.label, 'extension type');
        expect(decl.removalBlocked, isFalse);
        expect(findByQualified(result, 'DeadMeters.scaled'), isNull);
      },
    );

    test(
      'an extension type referenced only from its own body is dead',
      () async {
        final result = await runExtensions();
        expect(findByQualified(result, 'SelfMeters'), isNotNull);
      },
    );

    test('an extension type named as a type is never reported', () async {
      final result = await runExtensions();
      expect(findByQualified(result, 'Meters'), isNull);
    });

    test(
      '`-k extension-type` selects the extension types on their own, which `-k extension` does not',
      () async {
        expect(await byKind(.struct), {'DeadMeters', 'SelfMeters'});
        expect(
          await byKind(.namespace),
          isNot(contains(anyOf('DeadMeters', 'SelfMeters'))),
        );
      },
    );

    test(
      '`-k extension` alone keeps an extension whose members were never checked, reporting only a member-less one',
      () async {
        // Unchecked members can't be proven dead; `Hollow` has none.
        expect(await byKind(.namespace), {'Hollow'});
      },
    );

    test(
      'without extension candidates (`-k method`) the members are reported on their own',
      () async {
        final result = await runFinder(
          include: extensionFixture,
          exclude: const [],
          kinds: const {.method},
        );
        expect(result.unused.map((d) => d.qualifiedName).toSet(), {
          'DeadHelpers.first',
          'DeadHelpers.second',
          'LiveHelpers.stale',
          'shoutedOnce',
          'shoutedTwice',
          'ShownHelpers.shownButUnused',
        });
      },
    );
  });
}
