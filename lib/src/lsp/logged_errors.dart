/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// The errors that the server recently sent with `window/logMessage`.
final class LoggedErrors {
  /// Oldest first.
  final _messages = <String>[];

  static const _maxMessages = 50;

  void add(String message) {
    _messages.add(message);
    if (_messages.length > _maxMessages) {
      _messages.removeAt(0);
    }
  }

  /// Removes the server's log for the failed request [message], and returns it
  /// without that message. The log can arrive after the response, so this
  /// waits for it for up to a second.
  Future<String?> take(String message) async {
    final prefix = '$message: ';
    for (var tries = 0; tries < 100; tries++) {
      final index = _messages.indexWhere((e) => e.startsWith(prefix));
      if (index >= 0) {
        return _messages.removeAt(index).substring(prefix.length);
      }
      await Future<void>.delayed(const .new(milliseconds: 10));
    }
    return null;
  }
}
