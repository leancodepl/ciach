/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:path/path.dart' as p;

/// Returns the path of a `dart` executable, written to [dir], that runs a
/// fake analysis server. The server writes each message it gets to [log].
/// Like the Dart server, it analyzes the folder that it starts in, and reports
/// an error in the `marker.dart` there. After it gets another folder, it still
/// reports on the first one, then drops the error, and analyzes both folders.
/// It answers `documentSymbol` for `fail.dart` with an error. For each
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

void after(int milliseconds, void Function() action) =>
  Future.delayed(Duration(milliseconds: milliseconds), action);

void diagnostics(String uri, {required bool hasError}) => send({
'method': 'textDocument/publishDiagnostics',
'params': {
  'uri': uri,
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

void main(List<String> args) {
late String marker;
var reportedMarker = false;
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
        marker = '${(message['params']! as Map)['rootUri']}marker.dart';
        send({'id': id, 'result': {'capabilities': <String, Object?>{}}});
      case 'initialized':
        after(50, () => status(true));
        after(100, () => status(false));
        after(150, () {
          status(true);
          diagnostics(marker, hasError: true);
          reportedMarker = true;
        });
        after(200, () => status(false));
      case 'workspace/didChangeWorkspaceFolders':
        // An error that isn't reported yet is never dropped.
        final dropsMarker = reportedMarker;
        after(100, () {
          status(true);
          diagnostics(marker, hasError: true);
          diagnostics('file:///other.dart', hasError: false);
        });
        after(200, () => status(false));
        after(300, () {
          if (dropsMarker) {
            diagnostics(marker, hasError: false);
            diagnostics(marker, hasError: true);
          }
          status(true);
        });
        after(600, () => status(false));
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
