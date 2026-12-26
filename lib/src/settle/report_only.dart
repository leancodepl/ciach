/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/model/unused_declaration.dart';

extension ReportOnly on Map<Candidate, UnusedDeclaration> {
  /// Returns these findings, with [hint] and `removalBlocked` set on each one
  /// that [test] accepts.
  Map<Candidate, UnusedDeclaration> reportOnlyWhere(
    bool Function(Candidate candidate, UnusedDeclaration finding) test, {
    required String hint,
  }) => {
    for (final MapEntry(key: candidate, value: finding) in entries)
      candidate: test(candidate, finding)
          ? finding.copyWith(removalBlocked: true, hint: hint)
          : finding,
  };
}
