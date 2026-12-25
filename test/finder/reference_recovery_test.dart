/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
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
    Future<FinderResult> runXref() => runFinder(
      include: const [
        'lib/scenarios/xref_shapes.dart',
        'lib/scenarios/xref_event.dart',
        'lib/scenarios/xref_analytics.dart',
        'lib/scenarios/xref_uses.dart',
        'lib/scenarios/xref_surface.dart',
      ],
      exclude: const [],
    );

    // Not reported, because they are used:
    //
    // - `XrefLoadedState.hasActive` and `XrefLoadedState.ready`, only by an
    //   object pattern in another file;
    // - `XrefLoadedState.localFlag`, by an object pattern in the same file;
    // - `XrefEvent.signOut`, only by a dot shorthand in another library;
    // - `XrefEvent.signIn`, by a normal reference;
    // - `XrefSurface.glossy`, only through an override, from a file that does
    //   not import it.
    test('reports only the dead members', () async {
      check((await runXref()).unused).qualifiedNames.unorderedEquals([
        'xrefControl',
        'XrefEvent.deadEvent',
        'XrefLoadedState.deadShapeGetter',
        'XrefSurface.matte',
        // The functions that hold the uses, which nothing calls.
        'describeLocal',
        'describeShape',
        'describeSurface',
        'Emitter',
      ]);
    });

    test(
      'names the file that uses a member only through an override',
      () async {
        final result = await runXref();

        check(
          result.recoveredReferences
              .where((w) => w.qualifiedName == 'XrefSurface.glossy')
              .map((w) => p.basename(w.usageFilePath)),
        ).deepEquals([if (_serverMissesReferences) 'xref_uses.dart']);
      },
    );

    test(
      'each recovered reference is surfaced as a warning; normal and genuinely-dead declarations are not',
      () async {
        final result = await runXref();
        // Confirmed used by the secondary check.
        check(result.recoveredReferences.map((w) => w.qualifiedName))
          ..contains('XrefLoadedState.hasActive')
          ..contains('XrefLoadedState.ready')
          ..contains('XrefEvent.signOut')
          // Normally referenced -> not recovered, no warning.
          ..doesNotContain('XrefEvent.signIn')
          ..doesNotContain('XrefLoadedState.localFlag')
          // Genuinely dead -> stays a finding, not a warning.
          ..doesNotContain('XrefLoadedState.deadShapeGetter')
          ..doesNotContain('XrefEvent.deadEvent');
        // The warning carries the confirmed usage location and the hedge.
        check(
            result.recoveredReferences.firstWhere(
              (w) => w.qualifiedName == 'XrefEvent.signOut',
            ),
          )
          ..has(
            'usageFilePath',
            (r) => r.usageFilePath,
          ).endsWith('xref_uses.dart')
          ..has(
            'message',
            (r) => r.message,
          ).contains('likely a Dart SDK find-references');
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
      check(result.unused).qualifiedNames
        ..contains('_deadReady')
        ..doesNotContain('XrefLoadedState.ready')
        ..doesNotContain('liveReady');
    },
  );

  test('a top-level getter named in a show combinator is used', () async {
    final result = await runFinder(
      include: const ['lib/scenarios/show_combinator*.dart'],
      exclude: const [],
    );

    check(result.unused).qualifiedNames.deepEquals(['deadUnshownGetter']);
    final recovered = result.recoveredReferences.map((w) => w.qualifiedName);
    if (_serverMissesReferences) {
      check(recovered).contains('liveShownGetter');
    } else {
      check(recovered).isEmpty;
    }
  });

  // Two members share the simple name `status`. One is used only from another
  // file, and the other is never used. The recovery tells them apart by the
  // position of the definition.
  test('recovers the used one of two members with the same name', () async {
    final result = await runFinder(
      include: const [
        'lib/scenarios/xref_collision.dart',
        'lib/scenarios/xref_collision_uses.dart',
      ],
      exclude: const [],
    );

    check(
      result.unused,
    ).qualifiedNames.unorderedEquals(['DeadState.status', 'describe']);
    check(
      result.recoveredReferences.map((w) => w.qualifiedName).toSet(),
    ).deepEquals({if (_serverMissesReferences) 'LiveState.status'});
  });
}
