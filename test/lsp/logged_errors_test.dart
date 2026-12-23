/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/logged_errors.dart';
import 'package:test/test.dart';

void main() {
  test('`take` returns the log of the request that failed', () async {
    final errors = LoggedErrors()
      ..add('hover failed: Bad state')
      ..add('references failed: Null check');

    expect(await errors.take('references failed'), 'Null check');
  });

  test('`take` waits for a log that arrives after the response', () async {
    final errors = LoggedErrors();
    final log = errors.take('references failed');
    errors.add('references failed: Null check');

    expect(await log, 'Null check');
  });

  test('two requests that fail with the same message get a log each', () async {
    final errors = LoggedErrors();
    final logs = [errors.take('failed'), errors.take('failed')].wait;
    errors
      ..add('failed: first')
      ..add('failed: second');

    expect(await logs, ['first', 'second']);
  });

  test('`take` returns null when the server logs nothing', () async {
    final errors = LoggedErrors()..add('hover failed: Bad state');

    expect(await errors.take('references failed'), isNull);
  });

  test('only the last 50 logs are kept', () async {
    final errors = LoggedErrors();
    for (var i = 0; i <= 50; i++) {
      errors.add('$i failed: log');
    }

    expect(
      {
        for (final i in [0, 1]) i: await errors.take('$i failed'),
      },
      {0: null, 1: 'log'},
    );
  });
}
