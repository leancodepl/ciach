/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:async';

import 'package:ciach/src/lsp/outline.dart';

/// The outlines that the server published, and the callers that wait for one.
/// The keys are document URIs.
final class PublishedOutlines {
  final _outlines = <String, Outline>{};
  final _waiters = <String, Completer<Outline>>{};

  Outline? operator [](String uri) => _outlines[uri];

  void add(String uri, Outline outline) {
    _outlines[uri] = outline;
    _waiters.remove(uri)?.complete(outline);
  }

  /// Forgets the outline of [uri], whose content changes.
  void remove(String uri) => _outlines.remove(uri);

  /// Returns the next outline of [uri]. Throws a [TimeoutException] after
  /// [timeout], or the error of the next [fail] if that comes first.
  Future<Outline> next(String uri, Duration timeout) async {
    final waiter = _waiters.putIfAbsent(uri, Completer<Outline>.new);
    try {
      return await waiter.future.timeout(timeout);
    } on TimeoutException {
      _waiters.remove(uri);
      rethrow;
    }
  }

  void fail(Object error) {
    final waiters = List.of(_waiters.values);
    _waiters.clear();
    for (final waiter in waiters) {
      waiter.completeError(error);
    }
  }
}
