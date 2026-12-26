/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/util/log.dart';
import 'package:test/scaffolding.dart';

/// Returns the list that the messages of the `ciach.finder` logger at
/// [level] or above go to until the test ends.
List<String> finderLog(Level level) => logMessages('ciach.finder', level);

/// Returns the list that the messages of the logger named [loggerName] at
/// [level] or above go to until the test ends.
List<String> logMessages(String loggerName, Level level) {
  final messages = <String>[];
  final previous = Logger.root.level;
  Logger.root.level = level;
  final logging = Logger.root.onRecord
      .where((r) => r.loggerName == loggerName)
      .listen((r) => messages.add(r.message));
  addTearDown(() {
    Logger.root.level = previous;
    return logging.cancel();
  });
  return messages;
}
