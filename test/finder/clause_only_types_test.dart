/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/util/log.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/copy_tree.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  final fixturePath = examplePath;

  setUpAll(resolveExample);

  group('classes and mixins used only in clauses', () {
    const fixture = ['lib/scenarios/clause_only.dart'];

    test("reports exactly the fixture's dead declarations", () async {
      final result = await runFinder(include: fixture, exclude: const []);
      expect(result.unused.map((d) => (d.qualifiedName, d.hint)).toSet(), {
        ('Painter', Verdict.namedOnlyInClausesHint),
        ('Drawable', Verdict.namedOnlyInClausesHint),
        ('Plain', Verdict.namedOnlyInClausesHint),
        ('Checked.check', null),
        ('Primed.prime', null),
        ('Frame.frame', null),
        ('Holder', Verdict.namedOnlyInClausesHint),
        ('Sketch', Verdict.namedOnlyInClausesHint),
        ('Glazed', Verdict.namedOnlyInClausesHint),
        ('Lacquer.lacquer', null),
        ('useClauses', null),
      });
    });

    test(
      '--remove removes them and their clause entries and keeps the rest',
      () async {
        final copy = Directory.systemTemp.createTempSync('ciach_clauses_');
        addTearDown(() => copy.deleteSync(recursive: true));
        copyTree(.new(fixturePath), copy);
        final result = await Ciach(
          .new(
            rootPath: copy.path,
            includeGlobs: fixture,
            // With transitive reporting nothing in the fixture survives; the
            // test below covers that.
            transitive: false,
          ),
        ).run();

        removeDeclarations(result.unused, copy.path);

        final source = File(
          p.join(copy.path, fixture.single),
        ).readAsStringSync();
        expect(source, contains('class Canvas {\n}\n'));
        expect(source, contains('class Easel extends Object with Tidy {}\n'));
        expect(source, contains('class Checker with Checked {}\n'));
        expect(source, contains('class Held {}\n'));
        expect(source, contains('class Brushed with Primed, Brush {}\n'));
        expect(source, contains('class Sketched(final int size);\n'));
        expect(source, contains('class Varnished = Object with Varnish;\n'));
        expect(source, contains('class Lacquered = Object with Lacquer;\n'));
        expect(source, isNot(contains('Painter')));
        expect(source, isNot(contains('Drawable')));
        expect(source, isNot(contains('Plain')));
        expect(source, isNot(contains('Holder')));
        expect(source, isNot(contains('Sketch ')));
        expect(source, isNot(contains('Glazed')));
        expect(result.emptiedContainers.map((c) => c.name), [
          'Checked',
          'Frame',
          'Lacquer',
          'Primed',
        ]);
      },
    );

    test(
      'with --transitive, removes a type that only their headers use, without reaching the round limit',
      () async {
        const fixture = ['lib/scenarios/clause_only_transitive.dart'];
        final messages = <String>[];
        final logging = Logger.root.onRecord
            .where((r) => r.loggerName == 'ciach.finder')
            .listen((r) => messages.add(r.message));
        addTearDown(logging.cancel);
        final copy = Directory.systemTemp.createTempSync('ciach_clauses_');
        addTearDown(() => copy.deleteSync(recursive: true));
        copyTree(.new(fixturePath), copy);
        Future<FinderResult> run({required bool transitive}) => Ciach(
          .new(
            rootPath: copy.path,
            includeGlobs: fixture,
            transitive: transitive,
          ),
        ).run();
        Set<({String name, String? hint, String onlyReferencedFrom})> findings(
          FinderResult result,
        ) => {
          for (final d in result.unused)
            (
              name: d.qualifiedName,
              hint: d.hint,
              onlyReferencedFrom: d.onlyReferencedFrom
                  .map((r) => r.qualifiedName)
                  .join(', '),
            ),
        };
        const painter = (
          name: 'Painter',
          hint: Verdict.namedOnlyInClausesHint,
          onlyReferencedFrom: '',
        );
        const labeled = (
          name: 'Labeled',
          hint: Verdict.namedOnlyInClausesHint,
          onlyReferencedFrom: '',
        );
        const bordered = (
          name: 'Bordered',
          hint: Verdict.namedOnlyInClausesHint,
          onlyReferencedFrom: '',
        );

        expect(findings(await run(transitive: false)), {
          painter,
          labeled,
          bordered,
        });
        final result = await run(transitive: true);
        expect(findings(result), {
          (name: 'Shape', hint: null, onlyReferencedFrom: 'Painter'),
          painter,
          (name: 'Label', hint: null, onlyReferencedFrom: 'Labeled'),
          labeled,
          (name: 'Border', hint: null, onlyReferencedFrom: 'Bordered'),
          bordered,
        });
        expect(messages, isNot(contains(startsWith('Stopping after'))));

        removeDeclarations(result.unused, copy.path);

        final source = File(
          p.join(copy.path, fixture.single),
        ).readAsStringSync();
        expect(source, contains('class Tile {}\n'));
        expect(source, isNot(contains('Shape')));
        expect(source, isNot(contains('Painter')));
        expect(source, isNot(contains('Label')));
        expect(source, isNot(contains('Border')));
      },
    );
  });
}
