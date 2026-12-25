/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/copy_tree.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/finder_log.dart';
import '../support/temp_dir.dart';

void main() {
  setUpAll(resolveExample);

  group('classes and mixins used only in clauses', () {
    const fixture = ['lib/scenarios/clause_only.dart'];

    test("reports exactly the fixture's dead declarations", () async {
      final result = await runFinder(include: fixture, exclude: const []);
      check(
        result.unused.map((d) => (d.qualifiedName, d.hint)).toSet(),
      ).deepEquals({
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
        final copy = createTempDir();
        copyTree(.new(examplePath), copy);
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
        check(source)
          ..contains('class Canvas {\n}\n')
          ..contains('class Easel extends Object with Tidy {}\n')
          ..contains('class Checker with Checked {}\n')
          ..contains('class Held {}\n')
          ..contains('class Brushed with Primed, Brush {}\n')
          ..contains('class Sketched(final int size);\n')
          ..contains('class Varnished = Object with Varnish;\n')
          ..contains('class Lacquered = Object with Lacquer;\n')
          ..doesNotContain('Painter')
          ..doesNotContain('Drawable')
          ..doesNotContain('Plain')
          ..doesNotContain('Holder')
          ..doesNotContain('Sketch ')
          ..doesNotContain('Glazed');
        check(
          result.emptiedContainers.map((c) => c.name),
        ).deepEquals(['Checked', 'Frame', 'Lacquer', 'Primed']);
      },
    );

    test(
      'with --transitive, removes a type that only their headers use, without reaching the round limit',
      () async {
        const fixture = ['lib/scenarios/clause_only_transitive.dart'];
        final messages = finderLog(.INFO);
        final copy = createTempDir();
        copyTree(.new(examplePath), copy);
        Future<List<UnusedDeclaration>> run({required bool transitive}) async =>
            (await Ciach(
              .new(
                rootPath: copy.path,
                includeGlobs: fixture,
                transitive: transitive,
              ),
            ).run()).unused;
        Map<String, ({String? hint, String onlyReferencedFrom})> findings(
          List<UnusedDeclaration> unused,
        ) => {
          for (final d in unused)
            d.qualifiedName: (
              hint: d.hint,
              onlyReferencedFrom: d.onlyReferencedFrom
                  .map((r) => r.qualifiedName)
                  .join(', '),
            ),
        };
        const inClauses = (
          hint: Verdict.namedOnlyInClausesHint,
          onlyReferencedFrom: '',
        );
        const clauseOnly = {
          'Painter': inClauses,
          'Labeled': inClauses,
          'Bordered': inClauses,
        };

        check(findings(await run(transitive: false))).deepEquals(clauseOnly);
        final unused = await run(transitive: true);
        check(findings(unused)).deepEquals({
          ...clauseOnly,
          'Shape': (hint: null, onlyReferencedFrom: 'Painter'),
          'Label': (hint: null, onlyReferencedFrom: 'Labeled'),
          'Border': (hint: null, onlyReferencedFrom: 'Bordered'),
        });
        check(messages).not(.it()..any(.it()..startsWith('Stopping after')));

        removeDeclarations(unused, copy.path);

        final source = File(
          p.join(copy.path, fixture.single),
        ).readAsStringSync();
        check(source)
          ..contains('class Tile {}\n')
          ..doesNotContain('Shape')
          ..doesNotContain('Painter')
          ..doesNotContain('Label')
          ..doesNotContain('Border');
      },
    );
  });
}
