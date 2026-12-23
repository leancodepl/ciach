/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/util/log.dart';

import 'log_messages.dart';

/// Returns the list that the messages of the `ciach.finder` logger at
/// [level] or above go to until the test ends.
List<String> finderLog(Level level) => logMessages('ciach.finder', level);
