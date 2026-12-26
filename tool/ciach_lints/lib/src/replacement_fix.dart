/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';

/// An edit that writes [code] over [range], and imports the library [import]
/// when the file doesn't import it.
final class Replacement({
  required final SourceRange range,
  required final String code,
  final Uri? import,
  String? preview,
}) {
  /// What a message shows of [code]: all of it, unless the constructor gets a
  /// shorter text.
  final String preview = preview ?? code;
}

/// The library that declares `none`, `whereNot` and `firstWhereOrNull`.
final collectionLibrary = Uri.parse('package:collection/collection.dart');

/// A fix that makes one [replacement], whose preview is `{0}` in the title of
/// the fix.
abstract class ReplacementFix({required super.context})
    extends ResolvedCorrectionProducer {
  /// The edit, or `null` when the fix can't make one.
  Replacement? get replacement;

  @override
  CorrectionApplicability get applicability => .automatically;

  @override
  List<String> get fixArguments => [?replacement?.preview];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (replacement case final replacement?) {
      await builder.addDartFileEdit(file, (builder) {
        if (replacement.import case final library?) {
          builder.importLibrary(library);
        }
        builder.addSimpleReplacement(replacement.range, replacement.code);
      });
    }
  }
}
