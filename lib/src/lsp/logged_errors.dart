/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:async';

/// The errors that the server recently sent with `window/logMessage`.
final class LoggedErrors {
  /// Oldest first.
  final _messages = <String>[];

  final _added = StreamController<void>.broadcast(sync: true);

  static const _maxMessages = 50;

  void add(String message) {
    if (_added.isClosed) {
      return;
    }
    _messages.add(message);
    if (_messages.length > _maxMessages) {
      _messages.removeAt(0);
    }
    _added.add(null);
  }

  /// The server's log for the failed request [message]; it can arrive after
  /// the response, so this waits up to [timeout].
  Future<String?> take(
    String message, {
    Duration timeout = const .new(seconds: 1),
  }) async {
    final prefix = '$message: ';
    String? take() {
      final index = _messages.indexWhere((e) => e.startsWith(prefix));
      return index < 0
          ? null
          : _messages.removeAt(index).substring(prefix.length);
    }

    final deadline = DateTime.now().add(timeout);
    while (true) {
      if (take() case final logged?) {
        return logged;
      }
      final remaining = deadline.difference(.now());
      if (remaining <= .zero) {
        return null;
      }
      try {
        await _added.stream.first.timeout(remaining);
      } on Object {
        // Timed out, or closed.
        return take();
      }
    }
  }

  Future<void> close() => _added.close();
}
