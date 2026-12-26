/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:ciach/src/project_config/flutter_widget_previews.dart';
import 'package:test/scaffolding.dart';

import '../support/declarations.dart';

void main() {
  final rules = EntryPoints(
    flutterWidgetPreviewEntryPoints((
      name: 'app',
      dependencies: {'flutter'},
      yaml: null,
    )).toList(),
  );

  /// Returns the reason of the rule that matches a function annotated with
  /// [annotationClass], in a package that depends on Flutter.
  String? reasonFor(AnnotationClass annotationClass) => rules
      .match(
        declarationAt(
          'lib/button.dart',
          symbol('buttonPreview'),
          null,
          annotationClasses: [annotationClass],
        ),
      )
      ?.reason;

  const object = ResolvedClass('Object', null);

  test(
    "keeps a declaration annotated with Flutter's `Preview` or `MultiPreview`, or a subtype of either",
    () {
      const preview = ResolvedClass('Preview', 'flutter');
      const multiPreview = ResolvedClass('MultiPreview', 'flutter');
      final supertypes = {
        preview: {object},
        multiPreview: {object},
        const ResolvedClass('DarkPreview', 'app'): {preview, object},
        const ResolvedClass('ThemePreviews', 'app'): {multiPreview, object},
      };

      check({
        for (final MapEntry(:key, :value) in supertypes.entries)
          key.name: reasonFor(.new(key, value)),
      }).deepEquals({
        for (final annotation in supertypes.keys)
          annotation.name: 'shown by `flutter widget-preview`',
      });
    },
  );

  test('a `Preview` from another package is not a widget preview', () {
    check({
      for (final package in ['app', null])
        package: ?reasonFor(.new(.new('Preview', package), {object})),
    }).isEmpty;
  });

  test('a package that does not depend on Flutter has no preview rules', () {
    check(
      flutterWidgetPreviewEntryPoints((
        name: 'app',
        dependencies: {'meta'},
        yaml: null,
      )),
    ).isEmpty;
  });
}
