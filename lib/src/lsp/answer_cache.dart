/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/exceptions.dart';

/// The answers of the server to one kind of request. A failed request is sent
/// again the next time.
final class AnswerCache<K, T> {
  final _answers = <K, Future<T>>{};

  /// Returns the answer for [key], which [request] gets the first time.
  Future<T> get(K key, Future<T> Function() request) async {
    final answer = _answers[key] ??= request();
    try {
      return await answer;
    } on LspRequestException {
      if (identical(_answers[key], answer)) {
        _answers.remove(key)?.ignore();
      }
      rethrow;
    }
  }

  void remove(K key) => _answers.remove(key)?.ignore();

  void clear() => _answers.clear();
}
