/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/util/log.dart';
import 'package:test/test.dart';

/// Returns the list that the messages of the `ciach.finder` logger at
/// [level] or above go to until the test ends.
List<String> finderLog(Level level) {
  final lines = <String>[];
  final previous = Logger.root.level;
  Logger.root.level = level;
  final logging = Logger.root.onRecord
      .where((r) => r.loggerName == 'ciach.finder')
      .listen((r) => lines.add(r.message));
  addTearDown(() {
    Logger.root.level = previous;
    return logging.cancel();
  });
  return lines;
}
