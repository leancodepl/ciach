/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:async';

import 'package:ciach/src/util/cached_map.dart';

/// The exceptions that made requests fail, which the server only logs.
///
/// The server answers such a request with an error that says no more than
/// `An error occurred while handling textDocument/references request`. Right
/// after it, the server sends a `window/logMessage` with the same message,
/// `: `, and the exception with its stack trace.
///
/// The log doesn't name the request, so the n-th log with a message belongs to
/// the n-th request that failed with it. ciach can handle either of them first.
final class LoggedErrors {
  /// The exception of each failed request, by its message and by the number of
  /// requests that failed with that message before it.
  final _exceptions = CachedMap<(String, int), Completer<String>>(
    (_) => .new(),
  );

  final _logCounts = <String, int>{};

  final _requestCounts = <String, int>{};

  void add(String log) {
    const separator = ': ';
    if (log.split(separator) case [final message, _, ...]) {
      final exception = log.substring(message.length + separator.length);
      _next(message, _logCounts).complete(exception);
    }
  }

  /// Returns the exception that the server logs for a request that failed with
  /// [message], or `null` when it logs none within a second.
  Future<String?> take(String message) async {
    final exception = _next(message, _requestCounts);
    try {
      return await exception.future.timeout(const .new(seconds: 1));
    } on TimeoutException {
      return null;
    }
  }

  /// Returns the next exception for [message], and counts it in [counts].
  Completer<String> _next(String message, Map<String, int> counts) =>
      _exceptions[(
        message,
        counts.update(message, (count) => count + 1, ifAbsent: () => 0),
      )];
}
