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

  group('dead widget classes', () {
    // Scan only the widget fixture; cross-package references (e.g. the live
    // widget constructed in bin/app.dart) still resolve, since the analysis
    // server analyzes the whole package regardless of the candidate filter.
    Future<FinderResult> runWidgets() =>
        runFinder(include: ['lib/scenarios/widgets.dart'], exclude: const []);

    test(
      'reports a fully dead StatefulWidget as a class and couples its State',
      () async {
        final result = await runWidgets();
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        // The widget class itself is reported (its only references are its own
        // constructor and the `State<DeadStatefulWidget>` pairing)...
        expect(names, contains('DeadStatefulWidget'));
        // ...but not its constructor, and not the paired private State subclass,
        // which is not independently "unused" (createState references it).
        expect(names, isNot(contains('DeadStatefulWidget.new')));
        expect(names, isNot(contains('_DeadStatefulWidgetState')));
        // The State subclass is instead coupled to the widget's removal, so
        // `--remove` deletes both and never leaves `State<DeadStatefulWidget>`
        // referring to a deleted type.
        final widget = result.unused.firstWhere(
          (d) => d.name == 'DeadStatefulWidget',
        );
        expect(widget.kind, SymbolKind.class$);
        expect(widget.coupledRemovals, isNotEmpty);
      },
    );

    for (final transitive in [false, true]) {
      test(
        'a dead widget whose State is used elsewhere is report-only (transitive: $transitive)',
        () async {
          final result = await runFinder(
            include: ['lib/scenarios/widgets.dart'],
            exclude: const [],
            transitive: transitive,
          );
          final widget = findByQualified(result, 'KeyedWidget')!;
          expect(widget.removalBlocked, isTrue);
          expect(widget.coupledRemovals, isEmpty);
          expect(findByQualified(result, '_KeyedWidgetState'), isNull);
        },
      );
    }

    test('couples a State declared in another file', () async {
      final result = await runFinder(
        include: [
          'lib/scenarios/widgets.dart',
          'lib/scenarios/widgets_state.dart',
        ],
        exclude: const [],
      );
      final widget = findByQualified(result, 'SplitWidget')!;
      expect(widget.removalBlocked, isFalse);
      expect(widget.coupledRemovals.map((c) => c.filePath), [
        'lib/scenarios/widgets_state.dart',
      ]);
      expect(findByQualified(result, 'SplitWidgetState'), isNull);
    });

    test(
      'blocks a widget whose State in another file is not scanned',
      () async {
        final result = await runWidgets();
        final widget = findByQualified(result, 'SplitWidget')!;
        expect(widget.removalBlocked, isTrue);
        expect(widget.coupledRemovals, isEmpty);
      },
    );

    test(
      'never flags a live widget-style class or the State stand-in',
      () async {
        final names = (await runWidgets()).unused
            .map((d) => d.qualifiedName)
            .toSet();
        // Constructed from bin/app.dart -> a real external use.
        expect(names, isNot(contains('LiveWidget')));
        // Used as the supertype of the paired State subclasses.
        expect(names, isNot(contains('State')));
      },
    );
  });
}
