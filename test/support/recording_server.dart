/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:path/path.dart' as p;

/// Returns the path of a `dart` executable, written to [dir], that runs a
/// fake analysis server. The server writes each message it gets to [log].
/// After it gets a workspace folder, it reports idle, then analyzing, then
/// idle. It answers `documentSymbol` for `fail.dart` with an error. For each
/// document that it gets, it publishes an outline with one class, named the
/// whole text of the document: at once for an opened document, and after
/// 200 ms for a changed one.
String recordingServer(Directory dir, File log) {
  final server = File(p.join(dir.path, 'recording_server.dart'))
    ..writeAsStringSync(r'''
import 'dart:convert';
import 'dart:io';

void send(Map<String, Object?> message) {
final body = utf8.encode(jsonEncode({'jsonrpc': '2.0', ...message}));
stdout.add(utf8.encode('Content-Length: ${body.length}\r\n\r\n'));
stdout.add(body);
}

void publishOutline(Map<String, Object?> document, String text) {
  const range = {
    'start': {'line': 0, 'character': 0},
    'end': {'line': 0, 'character': 0},
  };
  send({
    'method': 'dart/textDocument/publishOutline',
    'params': {
      'uri': document['uri'],
      'outline': {
        'element': {'kind': 'COMPILATION_UNIT', 'name': ''},
        'range': range,
        'children': [
          {
            'element': {'kind': 'CLASS', 'name': text},
            'range': range,
          },
        ],
      },
    },
  });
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
      case 'textDocument/didOpen':
        final params = message['params']! as Map<String, Object?>;
        final document = params['textDocument']! as Map<String, Object?>;
        publishOutline(document, document['text']! as String);
      case 'textDocument/didChange':
        final params = message['params']! as Map<String, Object?>;
        final changes = params['contentChanges']! as List<Object?>;
        final text = (changes.single! as Map<String, Object?>)['text']!;
        Future.delayed(
          const Duration(milliseconds: 200),
          () => publishOutline(
            params['textDocument']! as Map<String, Object?>,
            text as String,
          ),
        );
      case 'textDocument/documentSymbol':
        final params = message['params']! as Map<String, Object?>;
        final document = params['textDocument']! as Map<String, Object?>;
        if ((document['uri']! as String).endsWith('fail.dart')) {
          send({'id': id, 'error': {'code': -32603, 'message': 'failed'}});
        } else {
          send({'id': id, 'result': <Object?>[]});
        }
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
      '#!/bin/sh\nexec "${Platform.resolvedExecutable}" "${server.path}" "${log.path}"\n',
    );
  Process.runSync('chmod', ['+x', script.path]);
  return script.path;
}
