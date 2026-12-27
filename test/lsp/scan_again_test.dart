/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/scan_again.dart';
import 'package:test/scaffolding.dart';

void main() {
  /// Returns the number of scans that [scanAgainAfterRestart] starts when the
  /// analysis restarts during the first [restarts] ones, and whether the last
  /// scan succeeded.
  Future<({int scans, bool succeeded})> scan({required int restarts}) async {
    var scans = 0;
    try {
      await scanAgainAfterRestart(() async {
        if (++scans <= restarts) {
          throw const AnalysisRestartedException();
        }
      });
      return (scans: scans, succeeded: true);
    } on AnalysisRestartedException {
      return (scans: scans, succeeded: false);
    }
  }

  test('scans again at most twice when the analysis restarts', () async {
    const expected = {
      0: (scans: 1, succeeded: true),
      1: (scans: 2, succeeded: true),
      2: (scans: 3, succeeded: true),
      3: (scans: 3, succeeded: false),
    };
    check({
      for (final restarts in expected.keys)
        restarts: await scan(restarts: restarts),
    }).deepEquals(expected);
  });
}
