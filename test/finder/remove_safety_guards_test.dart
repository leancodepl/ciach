/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/src/model/finder_result.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/test.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  group('remove-safety guards', () {
    // Scan only the guard fixture; its declarations are self-contained (kept
    // alive by in-file type references), so no cross-file setup is needed.
    Future<FinderResult> runGuards() =>
        runFinder(include: ['lib/scenarios/guards.dart'], exclude: const []);

    test(
      'a used enum whose values are all unused is reported once, as report-only',
      () async {
        final result = await runGuards();
        // No value is named and `.values` is never read, but the enum itself is
        // used, so removing the values would leave `enum EmptyableStatus {}`.
        // An enum whose `.values` is read counts as used instead; the group
        // about `.values` below tests that.
        expect(
          [
            for (final d in result.unused)
              if (d.qualifiedName.startsWith('EmptyableStatus'))
                (d.qualifiedName, d.kind, d.removalBlocked, d.hint),
          ],
          [
            (
              'EmptyableStatus',
              SymbolKind.enum$,
              true,
              'none of its values are used, and an enum needs at least one value',
            ),
          ],
        );
      },
    );

    test(
      'with `--kinds enum-value`, the dead values of an enum that stays are reported but removal-blocked',
      () async {
        final result = await runFinder(
          include: const ['lib/scenarios/guards.dart'],
          exclude: const [],
          kinds: const {.enumMember},
        );
        expect(
          [for (final d in result.unused) (d.qualifiedName, d.removalBlocked)],
          [
            ('EmptyableStatus.pending', true),
            ('EmptyableStatus.settled', true),
          ],
        );
      },
    );

    test(
      'the sole constructor of a live class with final fields is reported but removal-blocked',
      () async {
        final result = await runGuards();
        final decl = findByQualified(result, 'LabeledBox.new');
        expect(decl, isNotNull, reason: 'the dead constructor is still a find');
        expect(decl!.kind, SymbolKind.constructor);
        // Removing it would strand the `final label` field, so block removal.
        expect(decl.removalBlocked, isTrue);
      },
    );

    test(
      'a super-forwarding sole constructor is reported but removal-blocked',
      () async {
        final result = await runGuards();
        final decl = findByQualified(result, 'ForwardingChild.new');
        expect(decl, isNotNull);
        expect(decl!.kind, SymbolKind.constructor);
        // Removing it would leave an implicit default constructor calling a
        // non-existent zero-arg `super()`, so block removal.
        expect(decl.removalBlocked, isTrue);
      },
    );

    test(
      'a safe sole-constructor removal (no final fields, no super forwarding) is reported and NOT blocked',
      () async {
        final result = await runGuards();
        final decl = findByQualified(result, 'MutableBag.new');
        expect(decl, isNotNull, reason: 'still a real unused finding');
        // Nothing to strand and no super to break: safe to auto-remove.
        expect(
          decl!.removalBlocked,
          isFalse,
          reason: 'no final fields and no super forwarding',
        );
      },
    );

    test(
      'a sole constructor is removal-blocked exactly when the implicit `super()` would not compile',
      () async {
        final result = await runGuards();
        expect(
          [
            for (final name in [
              'ChildOfConstructorlessBase.new',
              'ChildOfNamedConstructorBase.new',
              'ChildOfRequiredNamedBase.new',
              'ChildOfOptionalNamedBase.new',
            ])
              (name, findByQualified(result, name)?.removalBlocked),
          ],
          [
            ('ChildOfConstructorlessBase.new', false),
            ('ChildOfNamedConstructorBase.new', true),
            ('ChildOfRequiredNamedBase.new', true),
            ('ChildOfOptionalNamedBase.new', false),
          ],
        );
      },
    );
  });
}
