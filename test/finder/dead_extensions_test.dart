/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  for (final (where, includePublic, exportedPackages) in const [
    ('by default', true, <String>[]),
    ('with `--no-public`', false, <String>[]),
    ('in an exported package', true, ['**']),
  ]) {
    test(
      'an unnamed extension and its members are reported as private $where',
      () async {
        final result = await runFinder(
          includePublic: includePublic,
          exportedPackages: exportedPackages,
          include: const ['lib/scenarios/unnamed_extensions.dart'],
          exclude: const [],
        );
        check(result.unused)
          ..has(
            'names and lines',
            (ds) => ds.map((d) => (d.qualifiedName, d.line)),
          ).deepEquals([
            ('sextupled', 22),
            ('isSmall', 25),
            ('ignored', 28),
            ('seven', 31),
            ('third', 38),
            ('extension on String', 42),
            // Every member of both extensions on `Duration` is dead.
            ('extension on Duration', 50),
            ('extension on Duration', 55),
            // One of the extensions on `Uri` has a live member.
            ('hasNoQuery', 64),
            ('hasNoFragment', 71),
          ])
          ..every(.it()..has('isPrivate', (d) => d.isPrivate).isTrue);
      },
    );
  }

  test(
    'an extension that only doc comments mention is doc-only unless a member is used',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/doc_only_extensions.dart'],
        exclude: const [],
      );

      check(result)
        ..docOnly.qualifiedNames.deepEquals([
          'LinkedWithDeadMembers',
          'LinkedWithLinkedMember',
          'LinkedWithLinkedMember.linked',
          'LinkedEmpty',
          'LinkedNamesake.LinkedWithUse',
        ])
        ..unused.qualifiedNames.deepEquals([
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

  test(
    'an extension or an extension type is reported whole when nothing uses it or its members, and otherwise only its dead members are',
    () async {
      final result = await runFinder(
        include: extensionFixture,
        exclude: const [],
      );
      check(result.unused)
        ..has(
          'names, kinds and columns',
          (ds) => ds.map((d) => (d.qualifiedName, d.kind.label, d.column)),
        ).deepEquals([
          ('DeadHelpers', 'extension', 11),
          ('LiveHelpers.stale', 'method', 7),
          // The finding of an unnamed extension starts at `extension`.
          ('extension on String', 'extension', 1),
          // A `show` names the extension.
          ('ShownHelpers.shownButUnused', 'method', 7),
          // It has no members.
          ('Hollow', 'extension', 11),
          // Type parameters stand where a name would.
          ('extension on List<T>', 'extension', 1),
          ('extension on T', 'extension', 1),
          ('DeadMeters', 'extension type', 16),
          // Only its own body names it.
          ('SelfMeters', 'extension type', 16),
          ('useEmptiedExtensions', 'function', 5),
        ])
        ..every(.it()..removalBlocked.isFalse);
    },
  );

  test(
    '`-k` with one kind reports an extension only when it has no unchecked members, and the members on their own without `extension`',
    () async {
      const expected = <SymbolKind, Set<String>>{
        // Unchecked members can't be proven dead; `Hollow` has none.
        .namespace: {'Hollow'},
        .struct: {'DeadMeters', 'SelfMeters'},
        .method: {
          'DeadHelpers.first',
          'DeadHelpers.second',
          'LiveHelpers.stale',
          'shoutedOnce',
          'shoutedTwice',
          'ShownHelpers.shownButUnused',
        },
      };
      check({
        for (final kind in expected.keys)
          kind: await findUnused(
            include: extensionFixture,
            exclude: const [],
            kinds: {kind},
          ),
      }).deepEquals(expected);
    },
  );
}
