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

  /// Checks which files the removal of each finding in widgets.dart and
  /// [otherFiles] also edits, and which findings `--remove` keeps.
  Future<void> checkWidgets({
    List<String> otherFiles = const [],
    bool transitive = false,
    required Map<String, List<String>> coupledFiles,
    required List<String> blocked,
  }) async {
    final result = await runFinder(
      include: ['lib/scenarios/widgets.dart', ...otherFiles],
      exclude: const [],
      transitive: transitive,
    );
    check(result.unused)
      ..has(
        'files of the coupled removals',
        (ds) => {
          for (final d in ds)
            d.qualifiedName: [for (final c in d.coupledRemovals) c.filePath],
        },
      ).deepEquals(coupledFiles)
      ..has(
        'blocked',
        (ds) => ds.where((d) => d.removalBlocked),
      ).qualifiedNames.deepEquals(blocked);
  }

  test(
    'couples the State of a dead widget, and blocks a widget whose State is used elsewhere or is not scanned',
    () => checkWidgets(
      coupledFiles: {
        'DeadStatefulWidget': ['lib/scenarios/widgets.dart'],
        'KeyedWidget': [],
        'KeyedWidget.createState': [],
        'SplitWidget': [],
        'SplitWidget.createState': [],
      },
      blocked: ['KeyedWidget', 'SplitWidget'],
    ),
  );

  test(
    'with transitive reporting, reports the State of a dead widget on its own, and blocks the same widgets',
    () => checkWidgets(
      transitive: true,
      coupledFiles: {
        'DeadStatefulWidget': [],
        '_DeadStatefulWidgetState': [],
        'KeyedWidget': [],
        'KeyedWidget.createState': [],
        'SplitWidget': [],
        'SplitWidget.createState': [],
      },
      blocked: ['KeyedWidget', 'SplitWidget'],
    ),
  );

  test(
    'couples a State declared in another file',
    () => checkWidgets(
      otherFiles: ['lib/scenarios/widgets_state.dart'],
      coupledFiles: {
        'DeadStatefulWidget': ['lib/scenarios/widgets.dart'],
        'KeyedWidget': [],
        'KeyedWidget.createState': [],
        'SplitWidget': ['lib/scenarios/widgets_state.dart'],
      },
      blocked: ['KeyedWidget'],
    ),
  );
}
