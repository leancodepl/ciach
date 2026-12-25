/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;

/// Returns the path of a `dart` executable, written to [dir], that runs a
/// fake analysis server. The server fails references like the Dart server: it
/// sends a bare error, then a logMessage. With [version], it also reports that
/// version in `initialize`.
String failingReferencesServer(Directory dir, {String? version}) => fakeServer(
  dir,
  version: version,
  onReferences: r'''
const error = 'An error occurred while handling '
    'textDocument/references request';
send({
  'id': id,
  'error': {'code': -32001, 'message': error},
});
send({
  'method': 'window/logMessage',
  'params': {
    'type': 1,
    'message': '$error: Null check operator used on a null value\n'
        '#0      ElementReferencesComputer.compute',
  },
});
''',
);

/// Returns the path of a `dart` executable, written to [dir], that runs a
/// fake analysis server, which runs the Dart statements [onReferences] for each
/// references request. Like the Dart server, it reports an error in the
/// `marker.dart` of the folder that it starts in, and drops and repeats that
/// report when it gets another folder. The statements can use:
///
/// - `id`, the id of the request;
/// - `requests`, the number of references requests so far;
/// - `idle`, a flag for the statements to set, `false` at first;
/// - `send(message)`, which sends a message to the client;
/// - `status(analyzing)`, which tells the client whether the server is
///   analyzing;
/// - `marker(hasError)`, which tells the client whether `marker.dart` has an
///   error.
///
/// With [version], the server reports that version in `initialize`. Without
/// [idleAtStart], it doesn't report that it is idle after it got another
/// folder.
String fakeServer(
  Directory dir, {
  required String onReferences,
  bool idleAtStart = true,
  String? version,
}) {
  final server = File(p.join(dir.path, 'server.dart'))
    ..writeAsStringSync('''
import 'dart:async';
import 'dart:convert';
import 'dart:io';

void send(Map<String, Object?> message) {
  final body = utf8.encode(jsonEncode({'jsonrpc': '2.0', ...message}));
  stdout.add(utf8.encode('Content-Length: \${body.length}\\r\\n\\r\\n'));
  stdout.add(body);
}

void status(bool analyzing) => send({
  'method': r'\$/analyzerStatus',
  'params': {'isAnalyzing': analyzing},
});

late String markerUri;

void marker(bool hasError) => send({
  'method': 'textDocument/publishDiagnostics',
  'params': {
    'uri': markerUri,
    'diagnostics': [
      if (hasError)
        {
          'range': {
            'start': {'line': 0, 'character': 0},
            'end': {'line': 0, 'character': 1},
          },
          'message': 'error',
        },
    ],
  },
});

var requests = 0;

var idle = false;

void main(List<String> args) {
  var buffer = <int>[];
  stdin.listen((chunk) {
    buffer.addAll(chunk);
    while (true) {
      final text = latin1.decode(buffer);
      final headerEnd = text.indexOf('\\r\\n\\r\\n');
      if (headerEnd < 0) return;
      final length = int.parse(
        RegExp(r'Content-Length: (\\d+)').firstMatch(text)!.group(1)!,
      );
      final start = headerEnd + 4;
      if (buffer.length < start + length) return;
      final message = jsonDecode(
        utf8.decode(buffer.sublist(start, start + length)),
      ) as Map<String, Object?>;
      buffer = buffer.sublist(start + length);
      final id = message['id'];
      switch (message['method']) {
        case 'initialize':
          markerUri = '\${(message['params']! as Map)['rootUri']}marker.dart';
          send({
            'id': id,
            'result': {
              'capabilities': <String, Object?>{},
              if (args.isNotEmpty)
                'serverInfo': {'name': 'fake', 'version': args.first},
            },
          });
        case 'initialized':
          marker(true);
          status(false);
        case 'workspace/didChangeWorkspaceFolders':
          marker(false);
          marker(true);
          if ($idleAtStart) status(false);
        case 'textDocument/hover':
          send({'id': id, 'result': null});
        case 'textDocument/references':
          requests++;
$onReferences
        case 'shutdown':
          send({'id': id, 'result': null});
        case 'exit':
          exit(0);
      }
    }
  });
}
''');
  final script = File(p.join(dir.path, 'dart'))
    ..writeAsStringSync(
      '#!/bin/sh\nexec "${Platform.resolvedExecutable}" "${server.path}"${version?.let((v) => ' "$v"') ?? ''}\n',
    );
  Process.runSync('chmod', ['+x', script.path]);
  return script.path;
}
