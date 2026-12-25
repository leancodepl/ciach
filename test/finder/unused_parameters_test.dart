/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/unused_parameters.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/dart_analyze.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/temp_dir.dart';

/// Runs the finder on `example/lib/scenarios/unused_parameters.dart`, whose
/// comments say which parameters are reported.
void main() {
  const fixture = 'lib/scenarios/unused_parameters.dart';
  const callers = 'lib/scenarios/unused_parameters_callers.dart';

  setUpAll(resolveExample);

  Future<FinderResult> run({
    List<String> include = const [fixture],
    Set<SymbolKind> kinds = FinderOptions.defaultKinds,
    bool includePublic = true,
  }) => runFinder(
    include: include,
    exclude: const [],
    kinds: kinds,
    includePublic: includePublic,
    transitive: true,
  );

  Set<String> parameters(FinderResult result) => {
    for (final finding in result.unused)
      if (finding.kind == parameterKind) finding.qualifiedName,
  };

  test(
    'reports the parameters that only calls use and that the bodies never read',
    () async {
      check(parameters(await run())).deepEquals({
        'log.level',
        '_sum.unused',
        'parse.strict',
        'forward.label',
        'onTap.index',
        'enroll.sample',
        'docLinked.unused',
        'Printer.write.prefix',
        'Printer.repeat.count',
        'Account.new.currency',
        'Dog.new.nickname',
        '_Cache._store.stamp',
        '_Ledger._post.memo',
        'schedule.delay',
        'notify.code',
        'notify.urgent',
        'record.level',
        'send.priority',
        'clear.reason',
        'shift.offset',
        'greet.suffix',
        'wait.delay',
        'tick.time',
        'Box.new.unused',
        '_Shelf._put.item',
        'ping.unused',
        'Shouting.shout.times',
        'Level.new.weight',
      });
    },
  );

  test('reports a parameter that `--remove` deletes, without a hint', () async {
    final log = (await run()).unused.singleWhere(
      (finding) => finding.qualifiedName == 'log.level',
    );

    check((
      log.kind.label,
      log.filePath,
      log.line,
      log.column,
      log.isPrivate,
      log.removalBlocked,
      log.hint,
    )).equals(('parameter', fixture, 23, 30, false, false, null));
  });

  test(
    'reports the parameters that `--remove` keeps as report-only, with a hint',
    () async {
      final reportOnly = (await run()).unused.where(
        (finding) => finding.kind == parameterKind && finding.removalBlocked,
      );

      check({
        for (final finding in reportOnly) (finding.qualifiedName, finding.hint),
      }).deepEquals({
        for (final name in [
          'Printer.write.prefix',
          '_Ledger._post.memo',
          'notify.code',
          'record.level',
          'send.priority',
          'greet.suffix',
          'enroll.sample',
          'wait.delay',
          'tick.time',
          'Box.new.unused',
          'ping.unused',
        ])
          (name, UnusedParameters.hint),
      });
    },
  );

  test(
    'reports an unused function, not its parameter, among the other kinds',
    () async {
      final names = (await run()).unused.map((f) => f.qualifiedName);

      check(names)
        ..contains('deadFunction')
        ..doesNotContain('deadFunction.unused');
    },
  );

  test(
    'with `--kinds parameter`, reports the parameter of a function that the kinds leave out',
    () async {
      final result = await run(kinds: const {parameterKind});

      check(
        result.unused.map((f) => f.kind).toSet(),
      ).deepEquals({parameterKind});
      check(parameters(result)).contains('deadFunction.unused');
    },
  );

  test('reports no parameter when `--kinds` leaves out `parameter`', () async {
    final result = await run(kinds: const {.function, .method});

    check(parameters(result)).isEmpty;
  });

  test(
    'with `--no-public`, reports only the parameters of private functions',
    () async {
      check(parameters(await run(includePublic: false))).deepEquals({
        '_sum.unused',
        '_Cache._store.stamp',
        '_Ledger._post.memo',
        '_Shelf._put.item',
      });
    },
  );

  test(
    '`--remove` deletes the parameters with their arguments, and the code still compiles',
    () async {
      final copy = createTempDir();
      for (final path in [
        fixture,
        callers,
        'pubspec.yaml',
        '.dart_tool/package_config.json',
      ]) {
        File(p.join(examplePath, path)).copySync(
          (File(
            p.join(copy.path, path),
          )..parent.createSync(recursive: true)).path,
        );
      }
      Future<FinderResult> runOnCopy() => Ciach(
        .new(
          rootPath: copy.path,
          includeGlobs: const [fixture],
          kinds: const {parameterKind},
        ),
      ).run();

      removeDeclarations((await runOnCopy()).unused, copy.path);

      final analysis = await dartAnalyze(p.join(copy.path, 'lib', 'scenarios'));
      check(
        analysis.exitCode,
        because: '${analysis.stdout}\n${analysis.stderr}',
      ).equals(0);
      // `relay` passed its `value` to `log`, whose `level` went with that
      // argument.
      check(parameters(await runOnCopy())).deepEquals({
        'Printer.write.prefix',
        '_Ledger._post.memo',
        'notify.code',
        'record.level',
        'send.priority',
        'greet.suffix',
        'enroll.sample',
        'wait.delay',
        'tick.time',
        'Box.new.unused',
        'ping.unused',
        'relay.value',
      });
    },
  );

  test(
    'keeps the parameter of a private method in a library with a part as report-only',
    () async {
      final result = await run(
        include: const [
          'lib/scenarios/unused_parameters_parts.dart',
          'lib/scenarios/unused_parameters_part.dart',
        ],
        kinds: const {parameterKind},
      );

      check({
        for (final finding in result.unused)
          (finding.qualifiedName, finding.removalBlocked),
      }).deepEquals({('_Tally._add.step', true)});
    },
  );
}
