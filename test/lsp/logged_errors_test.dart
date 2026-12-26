/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/logged_errors.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('`take` returns the log of the request that failed', () async {
    final errors = LoggedErrors()
      ..add('hover failed: Bad state')
      ..add('references failed: Null check');

    check(await errors.take('references failed')).equals('Null check');
  });

  test('`take` waits for a log that arrives after the response', () async {
    final errors = LoggedErrors();
    final log = errors.take('references failed');
    errors.add('references failed: Null check');

    check(await log).equals('Null check');
  });

  test('two requests that fail with the same message get a log each', () async {
    final errors = LoggedErrors();
    final logs = [errors.take('failed'), errors.take('failed')].wait;
    errors
      ..add('failed: first')
      ..add('failed: second');

    check(await logs).deepEquals(['first', 'second']);
  });

  test('`take` returns null when the server logs nothing', () async {
    final errors = LoggedErrors()..add('hover failed: Bad state');

    check(await errors.take('references failed')).isNull;
  });

  test('a log may contain `: ` and more lines', () async {
    final errors = LoggedErrors()
      ..add('references failed: Bad state: No element\n#0      main');

    check(
      await errors.take('references failed'),
    ).equals('Bad state: No element\n#0      main');
  });

  test('a log without an exception is ignored', () async {
    final errors = LoggedErrors()
      ..add('references failed')
      ..add('references failed: Null check');

    check(await errors.take('references failed')).equals('Null check');
  });
}
