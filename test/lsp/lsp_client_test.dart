@TestOn('!windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Position;
import 'package:test/test.dart';

import '../support/failing_references_server.dart';
import '../support/recording_server.dart';
import '../support/sdk_version.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = .systemTemp.createTempSync('ciach_lsp_test');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  // A `dart` that complains and dies after [seconds], like a compiled ciach
  // spawned as its own server did (#42).
  String fakeDart(String stderrText, int exitCode, {int seconds = 0}) {
    final script = File(p.join(tmp.path, 'dart'))
      ..writeAsStringSync('''
#!/bin/sh
sleep $seconds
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

  test(
    'unsaved edits reach the server before the workspace does, and `ensureOpen` keeps them',
    () async {
      final log = File(p.join(tmp.path, 'received.jsonl'));
      final options = p.join(tmp.path, 'analysis_options.yaml');
      final client = await LspClient.start(
        dartExecutable: recordingServer(tmp, log),
      );
      final dependency = p.join(tmp.path, 'dependency.dart');
      await client.initialize(
        tmp.uri,
        unsavedEdits: {options: '{}', dependency: '// edited'},
      );
      client.ensureOpen(File(dependency).uri, '');
      final waited = Stopwatch()..start();
      await client.waitForAnalysisComplete();
      expect(
        waited.elapsedMilliseconds,
        greaterThan(400),
        reason: 'an idle report about the start folder must not end the wait',
      );
      expect(client.diagnostics.keys, ['file:///other.dart']);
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
      expect(
        [
          for (final message in received)
            if (message case {
              'method': 'textDocument/didOpen',
              'params': {'textDocument': final document},
            })
              document,
        ],
        [
          {
            'uri': File(options).uri.toString(),
            'languageId': 'yaml',
            'version': 1,
            'text': '{}',
          },
          {
            'uri': File(dependency).uri.toString(),
            'languageId': 'dart',
            'version': 1,
            'text': '// edited',
          },
        ],
      );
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
        dartExecutable: recordingServer(tmp, log),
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
        dartExecutable: recordingServer(tmp, log),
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

  test('`documentSymbol` sends a failed request again the next time', () async {
    final log = File(p.join(tmp.path, 'received.jsonl'));
    final client = await LspClient.start(
      dartExecutable: recordingServer(tmp, log),
    );
    await client.initialize(tmp.uri);
    final failing = tmp.uri.resolve('fail.dart');
    for (var i = 0; i < 2; i++) {
      await expectLater(
        client.documentSymbol(failing),
        throwsA(isA<LspRequestException>()),
      );
    }
    await client.dispose();

    final requests = [
      for (final line in log.readAsLinesSync())
        if (jsonDecode(line) case {'method': 'textDocument/documentSymbol'})
          line,
    ];
    expect(requests, hasLength(2));
  });

  test(
    'an `outline` that is waiting throws the exit of a server that dies',
    () async {
      final client = await LspClient.start(
        dartExecutable: fakeDart('', 3, seconds: 1),
      );
      addTearDown(client.dispose);

      await expectLater(
        client.outline(
          tmp.uri.resolve('a.dart'),
          timeout: const .new(seconds: 30),
        ),
        throwsA(
          isA<AnalysisServerExitedException>().having(
            (e) => e.message,
            'message',
            contains('code 3'),
          ),
        ),
      );
    },
  );

  test(
    '`didChange` sends the next version of the document each time',
    () async {
      final log = File(p.join(tmp.path, 'received.jsonl'));
      final client = await LspClient.start(
        dartExecutable: recordingServer(tmp, log),
      );
      await client.initialize(tmp.uri);
      final a = tmp.uri.resolve('a.dart');
      client
        ..didOpen(a, 'a')
        ..didChange(a, 'b')
        ..didChange(a, 'c');
      await client.dispose();

      final versions = [
        for (final line in log.readAsLinesSync())
          if (jsonDecode(line) case {
            'method': 'textDocument/didOpen' || 'textDocument/didChange',
            'params': {'textDocument': {'version': final int version}},
          })
            version,
      ];
      expect(versions, [1, 2, 3]);
    },
  );

  test(
    'after `didChange`, `outline` waits for the outline of the new content',
    () async {
      final client = await LspClient.start(
        dartExecutable: recordingServer(
          tmp,
          .new(p.join(tmp.path, 'received.jsonl')),
        ),
      );
      addTearDown(client.dispose);
      await client.initialize(tmp.uri);
      final a = tmp.uri.resolve('a.dart');
      client.didOpen(a, 'before');
      await client.outline(a);
      client.didChange(a, 'after');

      final outline = await client.outline(a);
      expect(outline.children.single.element.name, 'after');
    },
  );

  test(
    'after `didChange`, `allSupertypes` answers for the new content',
    () async {
      final client = await LspClient.start();
      addTearDown(client.dispose);
      await client.initialize(tmp.uri);
      await client.waitForAnalysisComplete();
      final uri = tmp.uri.resolve('a.dart');
      const before = '''
class A {}
class B {}
class C extends A {}
''';
      File.fromUri(uri).writeAsStringSync(before);
      client.didOpen(uri, before);
      const c = Position(line: 2, character: 6);
      Future<Set<String>> supertypesOfC() async => {
        for (final type in await client.allSupertypes(
          (await client.typeHierarchyItems(uri, c)).single,
        ))
          type.name,
      };
      expect(await supertypesOfC(), contains('A'));

      client.didChange(uri, before.replaceFirst('extends A', 'extends B'));
      await client.waitForChangesAnalyzed();

      final supertypes = await supertypesOfC();
      expect(supertypes, contains('B'));
      expect(supertypes, isNot(contains('A')));
    },
  );

  test(
    '`waitForAnalysisComplete` returns after its timeout when the server never reports idle',
    () async {
      final client = await LspClient.start(
        dartExecutable: recordingServer(
          tmp,
          .new(p.join(tmp.path, 'received.jsonl')),
        ),
      );
      addTearDown(client.dispose);

      await client.waitForAnalysisComplete(
        timeout: const .new(milliseconds: 100),
      );
    },
  );

  test(
    '`outline` throws after its timeout when the server sends no outline',
    () async {
      final client = await LspClient.start(
        dartExecutable: recordingServer(
          tmp,
          .new(p.join(tmp.path, 'received.jsonl')),
        ),
      );
      addTearDown(client.dispose);

      await expectLater(
        client.outline(
          tmp.uri.resolve('a.dart'),
          timeout: const .new(milliseconds: 100),
        ),
        throwsA(
          isA<LspRequestException>().having(
            (e) => '$e',
            'message',
            contains('no outline arrived within '),
          ),
        ),
      );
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
