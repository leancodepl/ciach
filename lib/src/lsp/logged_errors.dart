/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:async';

import 'package:async/async.dart';
import 'package:ciach/src/util/cached_map.dart';

/// The logs that the server sends with `window/logMessage` for failed requests.
///
/// The server first answers such a request with an error whose message is
/// `An error occurred while handling textDocument/references request`. Then it
/// logs that message, `: `, and the exception with its stack trace.
final class LoggedErrors {
  final _logs = CachedMap<String, StreamController<String>>((_) => .new());

  late final _queues = CachedMap<String, StreamQueue<String>>(
    (message) => .new(_logs[message].stream),
  );

  void add(String log) {
    if (log.split(': ') case [final message, _, ...]) {
      _logs[message].add(log.substring(message.length + 2));
    }
  }

  /// Returns the exception that the server logs for a request that failed with
  /// [message], or `null` when it logs none within a second.
  Future<String?> take(String message) async {
    try {
      return await _queues[message].next.timeout(const .new(seconds: 1));
    } on TimeoutException {
      return null;
    }
  }
}
