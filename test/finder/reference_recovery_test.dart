/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/src/model/finder_result.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/sdk_version.dart';

/// Whether the analysis server of the SDK that runs the tests misses the
/// references that the recovery finds. Dart 3.14.0 fixes the bugs below, so
/// its server finds the references itself, and the recovery reports nothing:
///
/// - [dart-lang/sdk#63903](https://github.com/dart-lang/sdk/issues/63903)
/// - [dart-lang/sdk#63944](https://github.com/dart-lang/sdk/issues/63944)
final _serverMissesReferences = sdkVersion < .new(3, 14, 0);

void main() {
  setUpAll(resolveExample);

  group('cross-library reference recovery', () {
    // The consumer file must be scanned too, or the recovery can't see the
    // usage sites the reference index misses.
    Future<FinderResult> runXrefResult() => runFinder(
      include: const [
        'lib/scenarios/xref_shapes.dart',
        'lib/scenarios/xref_event.dart',
        'lib/scenarios/xref_analytics.dart',
        'lib/scenarios/xref_uses.dart',
        'lib/scenarios/xref_surface.dart',
      ],
      exclude: const [],
    );

    Future<Set<String>> runXref() async =>
        (await runXrefResult()).unused.map((d) => d.qualifiedName).toSet();

    test(
      'a getter/field used only by a cross-file object pattern is not flagged',
      () async {
        final names = await runXref();
        expect(names, isNot(contains('XrefLoadedState.hasActive')));
        expect(names, isNot(contains('XrefLoadedState.ready')));
      },
    );

    test(
      'a same-file object-pattern reference still keeps a getter alive',
      () async {
        expect(await runXref(), isNot(contains('XrefLoadedState.localFlag')));
      },
    );

    test(
      'an enum value used only via a cross-library dot-shorthand is not flagged',
      () async {
        expect(await runXref(), isNot(contains('XrefEvent.signOut')));
      },
    );

    test(
      'a member used only through an override from a file that does not import it is not flagged',
      () async {
        final result = await runXrefResult();
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        expect(names, isNot(contains('XrefSurface.glossy')));
        expect(names, contains('XrefSurface.matte'));
        expect(
          result.recoveredReferences
              .where((w) => w.qualifiedName == 'XrefSurface.glossy')
              .map((w) => p.basename(w.usageFilePath)),
          _serverMissesReferences ? ['xref_uses.dart'] : isEmpty,
        );
      },
    );

    test('a normally-referenced enum value is not flagged', () async {
      expect(await runXref(), isNot(contains('XrefEvent.signIn')));
    });

    test(
      'genuinely-dead members are still flagged — the recovery did not blind the detector',
      () async {
        final names = await runXref();
        expect(names, contains('XrefLoadedState.deadShapeGetter'));
        expect(names, contains('XrefEvent.deadEvent'));
      },
    );

    test(
      'each recovered reference is surfaced as a warning; normal and genuinely-dead declarations are not',
      () async {
        final result = await runXrefResult();
        final warned = result.recoveredReferences
            .map((w) => w.qualifiedName)
            .toSet();
        // Confirmed used by the secondary check.
        expect(
          warned,
          containsAll([
            'XrefLoadedState.hasActive',
            'XrefLoadedState.ready',
            'XrefEvent.signOut',
          ]),
        );
        // Normally referenced -> not recovered, no warning.
        expect(warned, isNot(contains('XrefEvent.signIn')));
        expect(warned, isNot(contains('XrefLoadedState.localFlag')));
        // Genuinely dead -> stays a finding, not a warning.
        expect(warned, isNot(contains('XrefLoadedState.deadShapeGetter')));
        expect(warned, isNot(contains('XrefEvent.deadEvent')));
        // The warning carries the confirmed usage location and the hedge.
        final signOut = result.recoveredReferences.firstWhere(
          (w) => w.qualifiedName == 'XrefEvent.signOut',
        );
        expect(signOut.usageFilePath, endsWith('xref_uses.dart'));
        expect(signOut.message, contains('likely a Dart SDK find-references'));
      },
      skip: _serverMissesReferences
          ? false
          : 'The analysis server of this SDK finds these references.',
    );
  });

  test(
    'transitive: a recovered member with a dead and a live use stays used',
    () async {
      final result = await runFinder(
        include: const [
          'lib/scenarios/xref_shapes.dart',
          'lib/scenarios/xref_surface.dart',
          'lib/scenarios/xref_dead_cycles.dart',
        ],
        exclude: const [],
        transitive: true,
      );
      final names = result.unused.map((d) => d.qualifiedName).toSet();
      expect(names, contains('_deadReady'));
      expect(names, isNot(contains('XrefLoadedState.ready')));
      expect(names, isNot(contains('liveReady')));
    },
  );

  test('a top-level getter named in a show combinator is used', () async {
    final result = await runFinder(
      include: const ['lib/scenarios/show_combinator*.dart'],
      exclude: const [],
    );
    final unused = result.unused.map((d) => d.qualifiedName).toSet();
    final recovered = result.recoveredReferences
        .map((w) => w.qualifiedName)
        .toSet();

    expect(unused, contains('deadUnshownGetter'));
    expect(unused, isNot(contains('liveShownGetter')));
    expect(
      recovered,
      _serverMissesReferences ? contains('liveShownGetter') : isEmpty,
    );
  });

  group('same-simple-name collision recovery', () {
    // Two members share the simple name `status`: one used only from another
    // file (must be recovered) and one never used (must stay flagged). Guards
    // the definition position-matching that tells them apart.
    Future<FinderResult> runCollision() => runFinder(
      include: const [
        'lib/scenarios/xref_collision.dart',
        'lib/scenarios/xref_collision_uses.dart',
      ],
      exclude: const [],
    );

    test(
      'recovers the used member and still flags the dead namesake',
      () async {
        final result = await runCollision();
        final unused = result.unused.map((d) => d.qualifiedName).toSet();
        final warned = result.recoveredReferences
            .map((w) => w.qualifiedName)
            .toSet();
        // The genuinely-dead namesake is still reported.
        expect(unused, contains('DeadState.status'));
        // The used-only-cross-file namesake is recovered, not reported.
        expect(unused, isNot(contains('LiveState.status')));
        expect(
          warned,
          _serverMissesReferences ? {'LiveState.status'} : isEmpty,
        );
      },
    );
  });
}
