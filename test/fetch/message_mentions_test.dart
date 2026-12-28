/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/fetch/message_mentions.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('finds each use of a message, but not its declarations', () {
    const mentions = {
      'String get hello;': false,
      "  String get hello => 'Hello';": false,
      'String hello(String name);': false,
      '/// No description provided for @hello.': false,
      'l10n.hello': true,
      'l10n.hello(name)': true,
      'l10n?.hello': true,
      r"'$hello'": true,
      r"'get $hello'": true,
      r"'String ${hello(name)}'": true,
      'final Strings(:hello) = l10n;': true,
      'final Strings(:String hello) = l10n;': true,
      '// They get\nhello;': true,
      '// A String\nhello(name);': true,
      '/// [Strings.hello]': true,
      'l10n.helloWorld': false,
    };
    check({
      for (final code in mentions.keys)
        code: mentionedNames(code).contains('hello'),
    }).deepEquals(mentions);
  });
}
