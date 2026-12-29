/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/fetch/message_mentions.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('finds each word of the code, its strings and its comments', () {
    const words = {
      'l10n.hello(name)': ['l10n', 'hello', 'name'],
      r"'$hello ${l10n?.bye}'": [r'$hello', 'hello', r'$', 'l10n', 'bye'],
      r'l10n.price$': ['l10n', r'price$', 'price'],
      r"'$hello$bye'": [r'$hello$bye', 'hello', 'bye'],
      'final Strings(:hello) = l10n;': ['final', 'Strings', 'hello', 'l10n'],
      '/// [Strings.hello]': ['Strings', 'hello'],
      'sign_in2': ['sign_in2'],
      '': <String>[],
    };
    check({
      for (final code in words.keys) code: wordsIn(code).toList(),
    }).deepEquals(words);
  });
}
