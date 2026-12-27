@TestOn('!windows')
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Position;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/dart_executable.dart';
import '../support/failing_references_server.dart';
import '../support/recording_server.dart';
import '../support/sdk_version.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = createTempDir());

  // A `dart` that complains and dies after [seconds], like a compiled ciach
  // spawned as its own server did (#42).
  String fakeDart(String stderrText, int exitCode, {int seconds = 0}) =>
      writeDartExecutable(
        tmp,
        'sleep $seconds; echo "$stderrText" >&2; exit $exitCode',
      );

  /// Starts a client of the server that [dartExecutable] runs, or else of the
  /// server of the SDK, and stops it after the test.
  Future<LspClient> start([String? dartExecutable]) async {
    final client = await LspClient.start(dartExecutable: dartExecutable);
    addTearDown(client.dispose);
    return client;
  }

  /// Starts a client as [start] does, and initializes it in the temporary
  /// directory.
  Future<LspClient> startInitialized([String? dartExecutable]) async {
    final client = await start(dartExecutable);
    await client.initialize(tmp.uri);
    return client;
  }

  /// Returns the messages that the [recordingServer] got after the user's
  /// folder.
  Iterable<Map<String, Object?>> messagesAfterFolder() =>
      messagesReceivedIn(tmp)
          .skipWhile(
            (message) =>
                message['method'] != 'workspace/didChangeWorkspaceFolders',
          )
          .skip(1);

  /// Returns the messages about a document that the [recordingServer] got after
  /// the user's folder.
  List<({String method, Uri document})> documentMessages() => [
    for (final message in messagesAfterFolder())
      if (message case {
        'method': final String method,
        'params': {'textDocument': {'uri': final String uri}},
      } when method.startsWith('textDocument/'))
        (method: method, document: .parse(uri)),
  ];

  test(
    'a server that dies during initialize reports its exit and stderr',
    () async {
      final client = await start(
        fakeDart('Could not find an option named --protocol.', 2),
      );

      await check(
        client.initialize(tmp.uri),
      ).throws<AnalysisServerExitedException>(
        .it()
          ..has('message', (e) => e.message).which(
            .it()
              ..contains('exited unexpectedly with code 2')
              ..contains('Could not find an option named --protocol.')
              ..contains(client.dartExecutable),
          ),
      );
    },
  );

  test('a silent death says so instead of showing empty stderr', () async {
    final client = await start(fakeDart('', 1));

    await check(
      client.initialize(tmp.uri),
    ).throws<AnalysisServerExitedException>(
      .it()
        ..has('message', (e) => e.message).which(
          .it()
            ..contains('code 1')
            ..contains('wrote nothing to stderr'),
        ),
    );
  });

  test(
    'a request the server threw on carries the exception it logged',
    () async {
      final client = await startInitialized(failingReferencesServer(tmp));

      await check(
        client.references(
          tmp.uri.resolve('a.dart'),
          const .new(line: 0, character: 0),
        ),
      ).throws<LspRequestException>(
        .it()
          ..has('method', (e) => e.method).equals('textDocument/references')
          ..has(
            'message',
            (e) => e.message,
          ).equals('Null check operator used on a null value')
          ..has(
            'detail',
            (e) => e.detail,
          ).equals('#0      ElementReferencesComputer.compute'),
      );
    },
  );

  test(
    'unsaved edits reach the server before the workspace does, and `ensureOpen` keeps them',
    () async {
      final options = p.join(tmp.path, 'analysis_options.yaml');
      final client = await start(recordingServer(tmp));
      final dependency = p.join(tmp.path, 'dependency.dart');
      await client.initialize(
        tmp.uri,
        unsavedEdits: {options: '{}', dependency: '// edited'},
      );
      client.ensureOpen(File(dependency).uri, '');
      final waited = Stopwatch()..start();
      await client.waitForAnalysisComplete();
      check(
        waited.elapsedMilliseconds,
        because: 'an idle report about the start folder must not end the wait',
      ).isGreaterThan(400);
      check(client.diagnostics.keys).deepEquals(['file:///other.dart']);
      await client.dispose();

      final received = messagesReceivedIn(tmp);
      Map<String, Object?> paramsOf(String method) =>
          received.firstWhere((m) => m['method'] == method)['params']!
              as Map<String, Object?>;
      final methods = [for (final message in received) message['method']];
      check(methods).deepEquals([
        'initialize',
        'initialized',
        'textDocument/didOpen',
        'textDocument/didOpen',
        'textDocument/didOpen',
        'workspace/didChangeWorkspaceFolders',
        'shutdown',
        'exit',
      ]);

      final startRoot = paramsOf('initialize')['rootUri']! as String;
      check(startRoot).not(.it()..equals(tmp.uri.toString()));
      check(Directory.fromUri(.parse(startRoot)).existsSync()).isFalse;
      check([
        for (final message in received)
          if (message case {
            'method': 'textDocument/didOpen',
            'params': {'textDocument': final document},
          })
            document,
      ]).deepEquals([
        {
          'uri': tmp.uri
              .resolve('${p.basename(Uri.parse(startRoot).path)}.dart')
              .toString(),
          'languageId': 'dart',
          'version': 1,
          'text': '}',
        },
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
      ]);
      check(
        (paramsOf('workspace/didChangeWorkspaceFolders')['event']!
            as Map<String, Object?>)['added'],
      ).isA<Iterable<Object?>>().deepEquals([
        {'uri': tmp.uri.toString(), 'name': 'root'},
      ]);
    },
  );

  test(
    '`closeAll` closes every open document and returns its URI, and `ensureOpen` opens a closed one again',
    () async {
      final client = await startInitialized(recordingServer(tmp));
      final a = tmp.uri.resolve('a.dart');
      final b = tmp.uri.resolve('b.dart');
      client
        ..didOpen(a, 'a')
        ..didOpen(b, 'b');
      final closed = client.closeAll();
      client.ensureOpen(a, 'a');
      await client.dispose();

      check(closed).deepEquals([a, b]);
      check(documentMessages()).deepEquals([
        (method: 'textDocument/didOpen', document: a),
        (method: 'textDocument/didOpen', document: b),
        (method: 'textDocument/didClose', document: a),
        (method: 'textDocument/didClose', document: b),
        (method: 'textDocument/didOpen', document: a),
      ]);
    },
  );

  test(
    '`documentSymbol` sends one request for a document until `didChange` changes it',
    () async {
      final client = await startInitialized(recordingServer(tmp));
      final a = tmp.uri.resolve('a.dart');
      client.didOpen(a, 'a');
      await client.documentSymbol(a);
      await client.documentSymbol(a);
      client.didChange(a, 'b');
      await client.documentSymbol(a);
      await client.dispose();

      check(documentMessages()).deepEquals([
        (method: 'textDocument/didOpen', document: a),
        (method: 'textDocument/documentSymbol', document: a),
        (method: 'textDocument/didChange', document: a),
        (method: 'textDocument/documentSymbol', document: a),
      ]);
    },
  );

  test('`documentSymbol` sends a failed request again the next time', () async {
    final client = await startInitialized(recordingServer(tmp));
    final failing = tmp.uri.resolve('fail.dart');
    for (var i = 0; i < 2; i++) {
      await check(client.documentSymbol(failing)).throws<LspRequestException>();
    }
    await client.dispose();

    check(documentMessages()).deepEquals([
      (method: 'textDocument/documentSymbol', document: failing),
      (method: 'textDocument/documentSymbol', document: failing),
    ]);
  });

  test(
    'an `outline` that is waiting throws the exit of a server that dies',
    () async {
      final client = await start(fakeDart('', 3, seconds: 1));

      await check(
        client.outline(
          tmp.uri.resolve('a.dart'),
          timeout: const .new(seconds: 30),
        ),
      ).throws<AnalysisServerExitedException>(
        .it()..has('message', (e) => e.message).contains('code 3'),
      );
    },
  );

  test(
    '`didChange` sends the next version of the document each time',
    () async {
      final client = await startInitialized(recordingServer(tmp));
      final a = tmp.uri.resolve('a.dart');
      client
        ..didOpen(a, 'a')
        ..didChange(a, 'b')
        ..didChange(a, 'c');
      await client.dispose();

      final versions = [
        for (final message in messagesAfterFolder())
          if (message case {
            'method': 'textDocument/didOpen' || 'textDocument/didChange',
            'params': {'textDocument': {'version': final int version}},
          })
            version,
      ];
      check(versions).deepEquals([1, 2, 3]);
    },
  );

  test(
    'after `didChange`, `outline` waits for the outline of the new content',
    () async {
      final client = await startInitialized(recordingServer(tmp));
      final a = tmp.uri.resolve('a.dart');
      client.didOpen(a, 'before');
      await client.outline(a);
      client.didChange(a, 'after');

      final outline = await client.outline(a);
      check(outline.children.single.element.name).equals('after');
    },
  );

  test(
    'after `didChange`, `allSupertypes` answers for the new content',
    () async {
      final client = await startInitialized();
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
      check(await supertypesOfC()).contains('A');

      client.didChange(uri, before.replaceFirst('extends A', 'extends B'));
      await client.waitForChangesAnalyzed();

      final supertypes = await supertypesOfC();
      check(supertypes)
        ..contains('B')
        ..doesNotContain('A');
    },
  );

  test(
    '`waitForAnalysisComplete` returns after its timeout when the server never reports idle',
    () async {
      final client = await start(recordingServer(tmp));

      await client.waitForAnalysisComplete(
        timeout: const .new(milliseconds: 100),
      );
    },
  );

  test(
    '`outline` throws after its timeout when the server sends no outline',
    () async {
      final client = await start(recordingServer(tmp));

      await check(
        client.outline(
          tmp.uri.resolve('a.dart'),
          timeout: const .new(milliseconds: 100),
        ),
      ).throws<LspRequestException>(
        .it()
          ..has('message', (e) => '$e').contains('no outline arrived within '),
      );
    },
  );

  test(
    '`serverVersion` is the SDK version that the server reports in `initialize`',
    () async {
      final client = await startInitialized();

      check(client.serverVersion).equals(sdkVersion);
    },
  );

  test(
    '`serverVersion` is `null` when the server reports a version that is not a semantic version',
    () async {
      final client = await startInitialized(
        failingReferencesServer(tmp, version: '3.14'),
      );

      check(client.serverVersion).isNull;
    },
  );

  test(
    '`serverVersion` is `null` when the server reports no version',
    () async {
      final client = await startInitialized(failingReferencesServer(tmp));

      check(client.serverVersion).isNull;
    },
  );
}
