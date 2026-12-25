/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Requests that the server rejects or never answers.
@TestOn('!windows')
library;

import 'dart:io';

import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;
import 'package:test/test.dart';

import '../support/failing_references_server.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('ciach_requests_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Starts a client of a server that runs [onReferences] for each references
  /// request. Without [idleAtStart], the server doesn't report that it is idle
  /// after it got [tmp].
  Future<LspClient> clientOf(
    String onReferences, {
    bool idleAtStart = true,
  }) async {
    final client = await LspClient.start(
      dartExecutable: fakeServer(
        tmp,
        onReferences: onReferences,
        idleAtStart: idleAtStart,
      ),
    );
    addTearDown(client.dispose);
    await client.initialize(tmp.uri);
    return client;
  }

  Future<List<Location>> referencesFrom(LspClient client) => client.references(
    tmp.uri.resolve('a.dart'),
    const .new(line: 0, character: 0),
  );

  // Answers with one reference, whose line is the number of requests so far.
  const answer = '''
send({'id': id, 'result': [{
  'uri': 'file:///a.dart',
  'range': {
    'start': {'line': requests, 'character': 0},
    'end': {'line': requests, 'character': 1},
  },
}]});
''';

  const reject = '''
send({'id': id, 'error': {'code': -32801, 'message': 'Document was modified'}});
''';

  test(
    'a request that the server rejects because a file changed is sent again once the server is idle',
    () async {
      final client = await clientOf('''
if (requests == 1) {
  status(true);
  $reject
  Timer(const Duration(milliseconds: 300), () {
    idle = true;
    status(false);
  });
} else if (idle) {
  $answer
} else {
  $reject
}
''');
      final references = await referencesFrom(client);

      expect(references.single.range.start.line, 2);
    },
  );

  test('requests that fail at once each report their own exception', () async {
    final client = await clientOf(r'''
if (requests == 3) {
  for (var i = 1; i <= 3; i++) {
    send({
      'id': (id as int) - 3 + i,
      'error': {'code': -32001, 'message': 'references failed'},
    });
    send({
      'method': 'window/logMessage',
      'params': {'type': 1, 'message': 'references failed: exception $i'},
    });
  }
}
''');
    final failures = [
      for (var i = 1; i <= 3; i++)
        expectLater(
          referencesFrom(client),
          throwsA(
            isA<LspRequestException>().having(
              (e) => e.message,
              'message',
              'exception $i',
            ),
          ),
        ),
    ];
    await failures.wait;
  });

  test('a request that the server rejects every time fails', () async {
    final client = await clientOf(reject);
    await expectLater(
      referencesFrom(client),
      throwsA(
        isA<LspRequestException>().having(
          (e) => e.message,
          'message',
          'Document was modified (error -32801)',
        ),
      ),
    );
  });

  test(
    'a request that an idle server never answers fails with an `UnansweredRequestException`',
    () async {
      final client = await clientOf('');
      client.requestTimeout = const .new(milliseconds: 100);
      await expectLater(
        referencesFrom(client),
        throwsA(
          isA<UnansweredRequestException>().having(
            (e) => e.method,
            'method',
            'textDocument/references',
          ),
        ),
      );
    },
  );

  test(
    'an answer that arrives while ciach is too busy to read it is not late',
    () async {
      // The server answers while the client is busy. The long message comes
      // first, so the answer isn't in the first chunk that the client reads.
      final client = await clientOf('''
Timer(const Duration(milliseconds: 100), () {
  send({
    'method': 'window/logMessage',
    'params': {'type': 4, 'message': 'x' * 1000000},
  });
  $answer
});
''');
      client.requestTimeout = const .new(milliseconds: 300);
      final references = referencesFrom(client);
      // Lets the client send the request.
      await Future<void>.delayed(const .new(milliseconds: 20));
      sleep(const .new(milliseconds: 600));

      expect(await references, hasLength(1));
    },
  );

  test(
    'a request may take longer than `requestTimeout` while the server is analyzing',
    () async {
      final client = await clientOf('''
if (requests == 1) {
  status(true);
  $answer
} else {
  Timer(const Duration(milliseconds: 500), () {
    $answer
  });
}
''');
      await referencesFrom(client);
      client.requestTimeout = const .new(milliseconds: 100);
      final references = await referencesFrom(client);

      expect(references, hasLength(1));
    },
  );

  test('a request that the server answers with `null` fails', () async {
    final client = await clientOf("send({'id': id, 'result': null});");
    await expectLater(
      referencesFrom(client),
      throwsA(isA<LspRequestException>()),
    );
  });

  group('a server that restarts its analysis', () {
    const answerNothing = "send({'id': id, 'result': <Object?>[]});";

    test('makes the check of its answers fail', () async {
      final client = await clientOf('marker(false); $answerNothing');
      await client.waitForAnalysisComplete();
      await client.checkAnalysisNotRestarted();
      await referencesFrom(client);

      await expectLater(
        client.checkAnalysisNotRestarted(),
        throwsA(isA<AnalysisRestartedException>()),
      );
    });

    test('makes a request that it never answers fail', () async {
      final client = await clientOf('marker(false);');
      await client.waitForAnalysisComplete();

      await expectLater(
        referencesFrom(client),
        throwsA(isA<AnalysisRestartedException>()),
      );
    });

    test(
      'before it was idle makes ciach wait until it is idle again',
      () async {
        final client = await clientOf('''
marker(false);
status(false);
Timer(const Duration(milliseconds: 300), () {
  marker(true);
  status(false);
});
$answerNothing
''', idleAtStart: false);
        await referencesFrom(client);
        final waited = Stopwatch()..start();
        await client.waitForAnalysisComplete();

        expect(waited.elapsedMilliseconds, greaterThan(200));
        await client.checkAnalysisNotRestarted();
      },
    );
  });
}
