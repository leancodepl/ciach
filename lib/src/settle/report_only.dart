/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/model/unused_declaration.dart';

extension ReportOnly on Iterable<UnusedDeclaration> {
  /// Returns these findings, with [hint] and `removalBlocked` set on each one
  /// that [test] accepts.
  List<UnusedDeclaration> reportOnlyWhere(
    bool Function(UnusedDeclaration finding) test, {
    required String hint,
  }) => [
    for (final finding in this)
      if (test(finding))
        finding.copyWith(removalBlocked: true, hint: hint)
      else
        finding,
  ];
}
