import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/util/log.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';

void main() {
  const failure = LspRequestException(
    'textDocument/references',
    'Null check operator used on a null value',
    detail: '#0      compute',
  );

  test(
    'a run collects what it reports, however deep, relative to its root',
    () async {
      final log = ProblemCollector('/pkg');
      await log.collect(() async {
        await Future<void>.delayed(.zero);
        recordProblem(
          'Could not find the references.',
          failure,
          path: '/pkg/lib/a.dart',
          position: const .new(line: 2, character: 4),
          name: 'A.foo',
        );
      });

      final problem = log.problems.single;
      check(problem)
        ..location.equals('lib/a.dart:3:5')
        ..name.equals('A.foo')
        ..cause.equals('Null check operator used on a null value')
        ..detail.equals('#0      compute');
    },
  );

  test('runs side by side keep their own', () async {
    final a = ProblemCollector('/a');
    final b = ProblemCollector('/b');
    await Future.wait([
      a.collect(() async => recordProblem('A', failure, path: '/a/x.dart')),
      b.collect(() async => recordProblem('B', failure, path: '/b/y.dart')),
    ]);
    check(a.problems.map((p) => p.summary)).deepEquals(['A']);
    check(b.problems.map((p) => p.summary)).deepEquals(['B']);
  });

  test('a file system error reads as what the OS said', () async {
    final log = ProblemCollector('/pkg');
    await log.collect(
      () async => recordProblem(
        'Could not read.',
        const FileSystemException(
          'Cannot open file',
          '/pkg/a.dart',
          .new('Permission denied', 13),
        ),
        path: '/pkg/a.dart',
      ),
    );
    check(log.problems.single.cause).equals('Permission denied');
  });

  test(
    'each is narrated at FINE, carrying it; outside a run, only that',
    () async {
      final records = <LogRecord>[];
      final level = Logger.root.level;
      Logger.root.level = .ALL;
      final subscription = Logger.root.onRecord.listen(records.add);
      addTearDown(() {
        Logger.root.level = level;
        return subscription.cancel();
      });

      recordProblem('Lost.', failure, path: '/pkg/lib/a.dart');
      await pumpEventQueue();

      final record = records.single;
      check(record)
        ..has('level', (l) => l.level).equals(.FINE)
        ..has('loggerName', (l) => l.loggerName).equals('ciach.finder')
        ..has('object', (l) => l.object)
            .isA<AnalysisProblem>()
            .has('filePath', (p) => p.filePath)
            .equals('/pkg/lib/a.dart');
    },
  );
}
