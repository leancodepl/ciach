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

import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/unused_parameters.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/example_package.dart';

/// Runs the finder on `example/lib/scenarios/unused_parameters.dart`, whose
/// comments say which parameters are reported.
void main() {
  const fixture = 'lib/scenarios/unused_parameters.dart';
  const callers = 'lib/scenarios/unused_parameters_callers.dart';

  setUpAll(resolveExample);

  Future<FinderResult> run({
    String? rootPath,
    List<String> include = const [fixture],
    Set<SymbolKind> kinds = FinderOptions.defaultKinds,
    bool includePublic = true,
  }) => Ciach(
    .new(
      rootPath: rootPath ?? examplePath,
      includeGlobs: include,
      kinds: kinds,
      includePublic: includePublic,
    ),
  ).run();

  Set<String> parameters(FinderResult result) => {
    for (final finding in result.unused)
      if (finding.kind == parameterKind) finding.qualifiedName,
  };

  test(
    'reports the parameters that only calls use and that the bodies never read',
    () async {
      expect(parameters(await run()), {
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

    expect(
      (
        log.kind.label,
        log.filePath,
        log.line,
        log.column,
        log.isPrivate,
        log.removalBlocked,
        log.hint,
      ),
      ('parameter', fixture, 23, 30, false, false, null),
    );
  });

  test(
    'reports the parameters that `--remove` keeps as report-only, with a hint',
    () async {
      final reportOnly = (await run()).unused.where(
        (finding) => finding.kind == parameterKind && finding.removalBlocked,
      );

      expect(
        {
          for (final finding in reportOnly)
            (finding.qualifiedName, finding.hint),
        },
        {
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
        },
      );
    },
  );

  test(
    'reports an unused function, not its parameter, among the other kinds',
    () async {
      final names = (await run()).unused.map((f) => f.qualifiedName);

      expect(names, contains('deadFunction'));
      expect(names, isNot(contains('deadFunction.unused')));
    },
  );

  test(
    'with `--kinds parameter`, reports the parameter of a function that the kinds leave out',
    () async {
      final result = await run(kinds: const {parameterKind});

      expect(result.unused.map((f) => f.kind).toSet(), {parameterKind});
      expect(parameters(result), contains('deadFunction.unused'));
    },
  );

  test('reports no parameter when `--kinds` leaves out `parameter`', () async {
    final result = await run(kinds: const {.function, .method});

    expect(parameters(result), isEmpty);
  });

  test(
    'with `--no-public`, reports only the parameters of private functions',
    () async {
      expect(parameters(await run(includePublic: false)), {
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
      final copy = Directory.systemTemp.createTempSync('ciach_parameters_');
      addTearDown(() => copy.deleteSync(recursive: true));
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
      const kinds = {parameterKind};

      removeDeclarations(
        (await run(rootPath: copy.path, kinds: kinds)).unused,
        copy.path,
      );

      final analysis = await Process.run(Platform.resolvedExecutable, [
        'analyze',
        'lib/scenarios',
      ], workingDirectory: copy.path);
      expect(
        analysis.exitCode,
        0,
        reason: '${analysis.stdout}\n${analysis.stderr}',
      );
      // `relay` passed its `value` to `log`, whose `level` went with that
      // argument.
      expect(parameters(await run(rootPath: copy.path, kinds: kinds)), {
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

      expect(
        {
          for (final finding in result.unused)
            (finding.qualifiedName, finding.removalBlocked),
        },
        {('_Tally._add.step', true)},
      );
    },
  );
}
