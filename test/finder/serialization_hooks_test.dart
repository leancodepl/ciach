/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  group('freezed union deserialization-only arms', () {
    // Whole-package analysis still resolves the cross-file `Base.fromJson` use.
    Future<Set<String>> runFreezedUnions() async {
      final result = await runFinder(
        include: const ['lib/scenarios/freezed_unions.dart'],
        exclude: const [],
      );
      return result.unused.map((d) => d.qualifiedName).toSet();
    }

    test('a redirecting-factory arm of a @Freezed union with a referenced '
        'fromJson is treated as used (was a false positive)', () async {
      final names = await runFreezedUnions();
      // Built only by the generated fromJson, never hand-called.
      check(names)
        ..doesNotContain('Base.contestEvent')
        ..doesNotContain('Base.matchEvent');
    });

    test('arms of a @freezed union with NO fromJson stay flagged', () async {
      final names = await runFreezedUnions();
      // `Standalone` is never deserialized, so its arms are genuinely dead.
      check(names)
        ..contains('Standalone.left')
        ..contains('Standalone.right');
    });

    test(
      'a redirecting factory on a NON-annotated class stays flagged, also when its `fromJson` is used',
      () async {
        final names = await runFreezedUnions();
        // The fix only exempts `@freezed`/`@Freezed` unions.
        check(names).contains('Plain.make');
      },
    );

    test(
      'a never-dispatched arm of a deserialized union is also suppressed '
      '(documented over-suppression: indistinguishable from a live arm)',
      () async {
        final names = await runFreezedUnions();
        // Genuinely dead, but statically indistinguishable from a live deser-only arm.
        check(names).doesNotContain('Base.deadArm');
      },
    );
  });

  group('toJson/fromJson serialization hooks', () {
    // Whole-package analysis still resolves the cross-file uses from bin/app.dart.
    Future<Set<String>> runSerialization({bool reportToJson = false}) async {
      final result = await runFinder(
        include: const ['lib/scenarios/serialization.dart'],
        exclude: const [],
        transitive: true,
        reportToJson: reportToJson,
      );
      return result.unused.map((d) => d.qualifiedName).toSet();
    }

    test(
      'a toJson() is exempt by convention, for any class, annotated or not — jsonEncode can call it invisibly',
      () async {
        final names = await runSerialization();
        check(names)
          ..doesNotContain('Plain.toJson')
          ..doesNotContain('Profile.toJson');
      },
    );

    test('a toJson() returning a non-Map JSON value — a List or a primitive — '
        'is exempt too, since those are valid json values', () async {
      final names = await runSerialization();
      check(names)
        ..doesNotContain('Listy.toJson')
        ..doesNotContain('Stringy.toJson');
    });

    test('a toJson() returning an unrelated domain type is not a JSON hook, so '
        'an unused one stays flagged even without the flag', () async {
      check(await runSerialization()).contains('Domainy.toJson');
    });

    test(
      'an unused fromJson is still reported, even on an annotated type',
      () async {
        final names = await runSerialization();
        check(names)
          ..contains('Plain.fromJson')
          ..contains('Profile.fromJson')
          ..contains('Point.fromJson');
      },
    );

    test(
      'a toJson with a visible `.toJson()` caller is never flagged',
      () async {
        check(await runSerialization()).doesNotContain('Visible.toJson');
        check(
          await runSerialization(reportToJson: true),
        ).doesNotContain('Visible.toJson');
      },
    );

    test('--also tojson re-enables reporting a dead toJson', () async {
      final names = await runSerialization(reportToJson: true);
      check(names)
        ..contains('Plain.toJson')
        ..contains('Profile.toJson');
      // The non-Map JSON-value hooks re-appear under the flag as well.
      check(names)
        ..contains('Listy.toJson')
        ..contains('Stringy.toJson');
      // fromJson reporting is independent of the toJson flag.
      check(names).contains('Plain.fromJson');
    });
  });
}
