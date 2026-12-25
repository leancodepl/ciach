/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:async';

/// The callers that wait for the server to become idle.
final class IdleWaiters {
  final _waiters = <Completer<void>>[];

  /// Completes at the next [complete], or after [timeout]. Throws the error of
  /// the next [fail] if that comes first.
  Future<void> wait(Duration timeout) {
    final completer = Completer<void>();
    _waiters.add(completer);
    final timer = Timer(timeout, () {
      if (_waiters.remove(completer)) {
        completer.complete();
      }
    });
    return completer.future.whenComplete(timer.cancel);
  }

  void complete() {
    for (final waiter in _removeAll()) {
      waiter.complete();
    }
  }

  void fail(Object error) {
    for (final waiter in _removeAll()) {
      waiter.completeError(error);
    }
  }

  List<Completer<void>> _removeAll() {
    final waiters = List.of(_waiters);
    _waiters.clear();
    return waiters;
  }
}
