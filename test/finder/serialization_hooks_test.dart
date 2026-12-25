/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  test(
    'reports the redirecting factories of a class, except for the ones of a `@freezed` union that `fromJson` builds',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/freezed_unions.dart'],
        exclude: const [],
      );

      // The generated `fromJson` builds `Base.contestEvent` and
      // `Base.matchEvent`. Nothing builds `Base.deadArm`, but it can't be told
      // apart from them, so it isn't reported either.
      check(result.unused).qualifiedNames.unorderedEquals([
        // `Standalone` has no `fromJson`.
        'Standalone.left',
        'Standalone.right',
        // `Plain` has no annotation, and its `fromJson` is used.
        'Plain.make',
      ]);
    },
  );

  group('of the unused serialization hooks', () {
    Future<FinderResult> run({bool reportToJson = false}) => runFinder(
      include: const ['lib/scenarios/serialization.dart'],
      exclude: const [],
      transitive: true,
      reportToJson: reportToJson,
    );

    const always = [
      // An unused `fromJson`, in a class with or without an annotation.
      'Plain.fromJson',
      'Profile.fromJson',
      'Point.fromJson',
      // This `toJson` returns an object that isn't a JSON value, so
      // `jsonEncode` can't use it.
      'Domainy.toJson',
      'Domainy.v',
    ];

    test('leaves out each `toJson` that `jsonEncode` can call', () async {
      check((await run()).unused).qualifiedNames.unorderedEquals(always);
    });

    test(
      'with `--also tojson`, reports each `toJson` that no code calls by name',
      () async {
        check(
          (await run(reportToJson: true)).unused,
        ).qualifiedNames.unorderedEquals([
          ...always,
          'Profile.toJson',
          // The fields are read only by the `toJson` of their class, which
          // returns a map, a list or a string.
          for (final name in ['Plain', 'Listy', 'Stringy']) ...[
            '$name.toJson',
            '$name.v',
          ],
        ]);
      },
    );
  });
}
