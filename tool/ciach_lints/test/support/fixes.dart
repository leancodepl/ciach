/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Applies a rule's fix to the code of a test.
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';

import 'flags.dart';

/// Creates the producer of a fix, such as `ReplaceWithLet.new`.
typedef FixProducer = CorrectionProducer Function({
  required CorrectionProducerContext context,
});

/// A test of a rule and its [fix].
abstract class FixTest() extends AnalysisRuleTest {
  FixProducer get fix;

  /// Checks that the ranges that are marked in [content] are flagged, as
  /// [assertDiagnosticsInRanges] does, and that the [fix] of all of them turns
  /// the code into [fixed], which compiles with no diagnostics. With [fixed]
  /// `null`, checks that the [fix] edits nothing.
  Future<void> assertFixes(
    String content, {
    required String? fixed,
    List<List<Pattern>> messageContainsAll = const [],
    List<Pattern> correctionContains = const [],
  }) async {
    await assertDiagnosticsInRanges(
      content,
      messageContainsAll: messageContainsAll,
      correctionContains: correctionContains,
    );
    final code = result.content;
    // Two fixes that add the same import insert the same edit; it is applied
    // once.
    final edits = {
      for (final change in await fixChanges(code))
        ...change.getFileEdit(testFile.path)!.edits,
    };
    // Later edits first, so that earlier offsets stay valid.
    final ordered = edits.toList()
      ..sort((a, b) => b.offset.compareTo(a.offset));
    check(edits.isEmpty ? null : SourceEdit.applySequence(code, ordered))
        .equals(fixed);
    if (fixed != null) {
      await resolveWithoutDiagnostics(fixed);
    }
  }

  /// Checks that the range that is marked in [content] is flagged with
  /// [replacement] as the suggestion in the message, and that the [fix]
  /// replaces it and adds [addedImport] at the start.
  Future<void> assertReplaces(
    String content,
    String replacement, {
    String addedImport = '',
  }) => assertFixes(
    content,
    messageContainsAll: [
      ["'$replacement'"],
    ],
    fixed: '$addedImport${replaceRanges(content, replacement)}',
  );

  /// Returns the change that the [fix] makes for each diagnostic of the rule
  /// in [code], leaving out the fixes that edit nothing.
  Future<List<SourceChange>> fixChanges(String code) async {
    final file = newFile(testFile.path, code);
    final unit = await resolveFile(file.path);
    final library = await unit.session.getResolvedLibrary(
      file.path,
    ) as ResolvedLibraryResult;
    return [
      for (final diagnostic in unit.diagnostics.where(
        (diagnostic) =>
            rule.diagnosticCodes.contains(diagnostic.diagnosticCode),
      ))
        if (await _changeFor(library, unit, diagnostic) case final change
            when change.getFileEdit(file.path) != null)
          change,
    ];
  }

  Future<SourceChange> _changeFor(
    ResolvedLibraryResult library,
    ResolvedUnitResult unit,
    Diagnostic diagnostic,
  ) async {
    final builder = ChangeBuilder(session: unit.session);
    await fix(
      context: .createResolved(
        libraryResult: library,
        unitResult: unit,
        diagnostic: diagnostic,
        selectionOffset: diagnostic.offset,
        selectionLength: diagnostic.length,
      ),
    ).compute(builder);
    return builder.sourceChange;
  }
}
