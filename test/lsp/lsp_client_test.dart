@TestOn('!windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location;
import 'package:test/test.dart';

import '../support/failing_references_server.dart';
import '../support/sdk_version.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = .systemTemp.createTempSync('ciach_lsp_test');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  // A `dart` that complains and dies, like a compiled ciach spawned as its own
  // server did (#42).
  String fakeDart(String stderrText, int exitCode) {
    final script = File(p.join(tmp.path, 'dart'))
      ..writeAsStringSync('''
#!/bin/sh
echo "$stderrText" >&2
exit $exitCode
''');
    Process.runSync('chmod', ['+x', script.path]);
    return script.path;
  }

  test(
    'a server that dies during initialize reports its exit and stderr',
    () async {
      final client = await LspClient.start(
        dartExecutable: fakeDart(
          'Could not find an option named --protocol.',
          2,
        ),
      );
      addTearDown(client.dispose);

      await expectLater(
        client.initialize(tmp.uri),
        throwsA(
          isA<AnalysisServerExitedException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('exited unexpectedly with code 2'),
              contains('Could not find an option named --protocol.'),
              contains(client.dartExecutable),
            ),
          ),
        ),
      );
    },
  );

  test('a silent death says so instead of showing empty stderr', () async {
    final client = await LspClient.start(dartExecutable: fakeDart('', 1));
    addTearDown(client.dispose);

    await expectLater(
      client.initialize(tmp.uri),
      throwsA(
        isA<AnalysisServerExitedException>().having(
          (e) => e.message,
          'message',
          allOf(contains('code 1'), contains('wrote nothing to stderr')),
        ),
      ),
    );
  });

  test(
    'a request the server threw on carries the exception it logged',
    () async {
      final client = await LspClient.start(
        dartExecutable: failingReferencesServer(tmp),
      );
      addTearDown(client.dispose);
      await client.initialize(tmp.uri);

      await expectLater(
        client.references(
          tmp.uri.resolve('a.dart'),
          const .new(line: 0, character: 0),
        ),
        throwsA(
          isA<LspRequestException>()
              .having((e) => e.method, 'method', 'textDocument/references')
              .having(
                (e) => e.message,
                'message',
                'Null check operator used on a null value',
              )
              .having(
                (e) => e.detail,
                'detail',
                '#0      ElementReferencesComputer.compute',
              ),
        ),
      );
    },
  );

  /// Starts a client of a server that runs [onReferences] for each references
  /// request.
  Future<LspClient> clientOf(String onReferences) async {
    final client = await LspClient.start(
      dartExecutable: fakeServer(tmp, onReferences: onReferences),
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

  // Writes each message it gets to the file named by its first argument. After
  // it gets a workspace folder, it reports idle, then analyzing, then idle.
  String recordingServer(File log) {
    final server = File(p.join(tmp.path, 'recording_server.dart'))
      ..writeAsStringSync(r'''
import 'dart:convert';
import 'dart:io';

void send(Map<String, Object?> message) {
  final body = utf8.encode(jsonEncode({'jsonrpc': '2.0', ...message}));
  stdout.add(utf8.encode('Content-Length: ${body.length}\r\n\r\n'));
  stdout.add(body);
}

void status(bool analyzing) => send({
  'method': r'$/analyzerStatus',
  'params': {'isAnalyzing': analyzing},
});

void main(List<String> args) {
  final log = File(args.first);
  var buffer = <int>[];
  stdin.listen((chunk) {
    buffer.addAll(chunk);
    while (true) {
      final text = latin1.decode(buffer);
      final headerEnd = text.indexOf('\r\n\r\n');
      if (headerEnd < 0) return;
      final length = int.parse(
        RegExp(r'Content-Length: (\d+)').firstMatch(text)!.group(1)!,
      );
      final start = headerEnd + 4;
      if (buffer.length < start + length) return;
      final message = jsonDecode(
        utf8.decode(buffer.sublist(start, start + length)),
      ) as Map<String, Object?>;
      buffer = buffer.sublist(start + length);
      log.writeAsStringSync('${jsonEncode(message)}\n', mode: FileMode.append);
      final id = message['id'];
      switch (message['method']) {
        case 'initialize':
          send({'id': id, 'result': {'capabilities': <String, Object?>{}}});
        case 'workspace/didChangeWorkspaceFolders':
          Future.delayed(const Duration(milliseconds: 100), () => status(false));
          Future.delayed(const Duration(milliseconds: 300), () => status(true));
          Future.delayed(const Duration(milliseconds: 600), () => status(false));
        case 'textDocument/documentSymbol':
          send({'id': id, 'result': <Object?>[]});
        case 'shutdown':
          send({'id': id, 'result': null});
        case 'exit':
          exit(0);
      }
    }
  });
}
''');
    final script = File(p.join(tmp.path, 'dart'))
      ..writeAsStringSync(
        '#!/bin/sh\nexec "${Platform.resolvedExecutable}" "${server.path}" "${log.path}"\n',
      );
    Process.runSync('chmod', ['+x', script.path]);
    return script.path;
  }

  test(
    'rewritten analysis options reach the server before the workspace does',
    () async {
      final log = File(p.join(tmp.path, 'received.jsonl'));
      final options = p.join(tmp.path, 'analysis_options.yaml');
      final client = await LspClient.start(
        dartExecutable: recordingServer(log),
      );
      await client.initialize(tmp.uri, analysisOptions: {options: '{}'});
      final waited = Stopwatch()..start();
      await client.waitForAnalysisComplete();
      expect(
        waited.elapsedMilliseconds,
        greaterThan(400),
        reason:
            'an idle report before the analysis starts must not end the wait',
      );
      await client.dispose();

      final received = [
        for (final line in log.readAsLinesSync())
          jsonDecode(line) as Map<String, Object?>,
      ];
      Map<String, Object?> paramsOf(String method) =>
          received.firstWhere((m) => m['method'] == method)['params']!
              as Map<String, Object?>;
      final methods = [for (final message in received) message['method']];
      final opened = methods.indexOf('textDocument/didOpen');
      final added = methods.indexOf('workspace/didChangeWorkspaceFolders');
      expect(opened, greaterThan(methods.indexOf('initialized')));
      expect(added, greaterThan(opened));

      final startRoot = paramsOf('initialize')['rootUri']! as String;
      expect(startRoot, isNot(tmp.uri.toString()));
      expect(Directory.fromUri(.parse(startRoot)).existsSync(), isFalse);
      expect(paramsOf('textDocument/didOpen'), {
        'textDocument': {
          'uri': File(options).uri.toString(),
          'languageId': 'yaml',
          'version': 1,
          'text': '{}',
        },
      });
      expect(
        (paramsOf('workspace/didChangeWorkspaceFolders')['event']!
            as Map<String, Object?>)['added'],
        [
          {'uri': tmp.uri.toString(), 'name': 'root'},
        ],
      );
    },
  );

  test(
    '`closeAll` closes every open document and returns its URI, and `ensureOpen` opens a closed one again',
    () async {
      final log = File(p.join(tmp.path, 'received.jsonl'));
      final client = await LspClient.start(
        dartExecutable: recordingServer(log),
      );
      await client.initialize(tmp.uri);
      final a = tmp.uri.resolve('a.dart');
      final b = tmp.uri.resolve('b.dart');
      client
        ..didOpen(a, 'a')
        ..didOpen(b, 'b');
      final closed = client.closeAll();
      client.ensureOpen(a, 'a');
      await client.dispose();

      expect(closed, [a, b]);
      final documentMessages = [
        for (final line in log.readAsLinesSync())
          if (jsonDecode(line) case {
            'method': final String method,
            'params': {'textDocument': {'uri': final String uri}},
          } when method.startsWith('textDocument/'))
            (method, uri),
      ];
      expect(documentMessages, [
        ('textDocument/didOpen', a.toString()),
        ('textDocument/didOpen', b.toString()),
        ('textDocument/didClose', a.toString()),
        ('textDocument/didClose', b.toString()),
        ('textDocument/didOpen', a.toString()),
      ]);
    },
  );

  test(
    '`documentSymbol` sends one request for a document until `didChange` changes it',
    () async {
      final log = File(p.join(tmp.path, 'received.jsonl'));
      final client = await LspClient.start(
        dartExecutable: recordingServer(log),
      );
      await client.initialize(tmp.uri);
      final a = tmp.uri.resolve('a.dart');
      client.didOpen(a, 'a');
      await client.documentSymbol(a);
      await client.documentSymbol(a);
      client.didChange(a, 'b');
      await client.documentSymbol(a);
      await client.dispose();

      final methods = [
        for (final line in log.readAsLinesSync())
          if (jsonDecode(line) case {
            'method': final String method,
          } when method.startsWith('textDocument/'))
            method,
      ];
      expect(methods, [
        'textDocument/didOpen',
        'textDocument/documentSymbol',
        'textDocument/didChange',
        'textDocument/documentSymbol',
      ]);
    },
  );

  test(
    '`serverVersion` is the SDK version that the server reports in `initialize`',
    () async {
      final client = await LspClient.start();
      addTearDown(client.dispose);
      await client.initialize(tmp.uri);

      expect(client.serverVersion, sdkVersion);
    },
  );

  test(
    '`serverVersion` is `null` when the server reports a version that is not a semantic version',
    () async {
      final client = await LspClient.start(
        dartExecutable: failingReferencesServer(tmp, version: '3.14'),
      );
      addTearDown(client.dispose);
      await client.initialize(tmp.uri);

      expect(client.serverVersion, isNull);
    },
  );

  test(
    '`serverVersion` is `null` when the server reports no version',
    () async {
      final client = await LspClient.start(
        dartExecutable: failingReferencesServer(tmp),
      );
      addTearDown(client.dispose);
      await client.initialize(tmp.uri);

      expect(client.serverVersion, isNull);
    },
  );
}
