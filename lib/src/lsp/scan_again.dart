/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/util/log.dart';

final _log = Logger('ciach.finder');

/// Returns the result of [scan]. Runs it again, up to twice, when it throws an
/// [AnalysisRestartedException], and rethrows the third one.
Future<T> scanAgainAfterRestart<T>(Future<T> Function() scan) async {
  for (var scansLeft = 2; ; scansLeft--) {
    try {
      return await scan();
    } on AnalysisRestartedException {
      if (scansLeft == 0) {
        rethrow;
      }
      _log.info(
        'The analysis server restarted its analysis, because a file such as `pubspec.yaml` changed. Scanning again…',
      );
    }
  }
}
