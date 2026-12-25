/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Expectations that `package:checks` lacks.
library;

import 'package:checks/checks.dart';
import 'package:config/config.dart' show UsageException;

extension IterableLacks<T> on Subject<Iterable<T>> {
  void doesNotContain(T element) => not(.it()..contains(element));
}

extension StringLacks on Subject<String> {
  void doesNotContain(Pattern pattern) => not(.it()..contains(pattern));
}

extension FormatExceptionMessage on Subject<FormatException> {
  Subject<String> get message => has('message', (e) => e.message);
}

extension UsageExceptionMessage on Subject<UsageException> {
  Subject<String> get message => has('message', (e) => e.message);
}
