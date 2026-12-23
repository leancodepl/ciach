/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:async';

import 'package:async/async.dart';
import 'package:ciach/src/util/cached_map.dart';

/// The exceptions that made requests fail, which the server only logs.
///
/// The server answers such a request with an error that says no more than
/// `An error occurred while handling textDocument/references request`. Right
/// after it, the server sends a `window/logMessage` with the same message,
/// `: `, and the exception with its stack trace.
///
/// The log doesn't name the request, so the logs with one message go to the
/// requests that failed with it, in order. A log waits here for its request or
/// the request for its log, because ciach can handle either of them first.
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
