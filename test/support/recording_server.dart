/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// A fake analysis server, which is this file run as a program, and the
/// functions that a test uses to run it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'dart_executable.dart';
import 'server_messages.dart';

/// Returns the path of a `dart` executable, written to [dir], that runs a
/// fake analysis server. [messagesReceivedIn] returns the messages that it got.
/// Like the Dart server, it analyzes the folder that it starts in, and reports
/// an error in the `marker.dart` there. After it gets another folder, it still
/// reports on the first one, then drops the error, and analyzes the new folder.
/// It answers `documentSymbol` for `fail.dart` with an error. For each
/// document that it gets, it publishes an outline with one class, named the
/// whole text of the document: at once for an opened document, and after
/// 200 ms for a changed one.
String recordingServer(Directory dir) => writeDartProxy(
  dir,
  p.absolute('test', 'support', 'recording_server.dart'),
  arguments: [_logIn(dir).path],
);

/// Returns the messages that the [recordingServer] in [dir] got so far.
List<Map<String, Object?>> messagesReceivedIn(Directory dir) => [
  for (final line in _logIn(dir).readAsLinesSync())
    jsonDecode(line) as Map<String, Object?>,
];

File _logIn(Directory dir) => .new(p.join(dir.path, 'received.jsonl'));

Future<void> main(List<String> args) {
  final log = File(args.single);
  late String marker;
  var reportedMarker = false;
  return serve((message) {
    log.writeAsStringSync('${jsonEncode(message)}\n', mode: .append);
    final id = message['id'];
    switch (message) {
      case {'method': 'initialize', 'params': {'rootUri': final String root}}:
        marker = '${root}marker.dart';
        send({
          'id': id,
          'result': {'capabilities': <String, Object?>{}},
        });
      case {'method': 'initialized'}:
        _after(50, () => sendStatus(analyzing: true));
        _after(100, () => sendStatus(analyzing: false));
        _after(150, () {
          sendStatus(analyzing: true);
          _publishDiagnostics(marker, hasError: true);
          reportedMarker = true;
        });
        _after(200, () => sendStatus(analyzing: false));
      case {'method': 'workspace/didChangeWorkspaceFolders'}:
        // An error that isn't reported yet is never dropped.
        final dropsMarker = reportedMarker;
        _after(100, () {
          sendStatus(analyzing: true);
          _publishDiagnostics(marker, hasError: true);
          _publishDiagnostics('file:///other.dart', hasError: false);
        });
        _after(200, () => sendStatus(analyzing: false));
        _after(300, () {
          if (dropsMarker) {
            _publishDiagnostics(marker, hasError: false);
          }
          sendStatus(analyzing: true);
        });
        _after(600, () => sendStatus(analyzing: false));
      case {
        'method': 'textDocument/didOpen',
        'params': {
          'textDocument': {'uri': final String uri, 'text': final String text},
        },
      }:
        _publishOutline(uri, text);
      case {
        'method': 'textDocument/didChange',
        'params': {
          'textDocument': {'uri': final String uri},
          'contentChanges': [{'text': final String text}],
        },
      }:
        _after(200, () => _publishOutline(uri, text));
      case {
        'method': 'textDocument/documentSymbol',
        'params': {'textDocument': {'uri': final String uri}},
      }:
        send({
          'id': id,
          if (uri.endsWith('fail.dart'))
            'error': {'code': -32603, 'message': 'failed'}
          else
            'result': <Object?>[],
        });
    }
  });
}

void _after(int milliseconds, void Function() action) =>
    Timer(.new(milliseconds: milliseconds), action);

/// Publishes an outline with one class, named [className], for the document at
/// [uri].
void _publishOutline(String uri, String className) {
  const range = {
    'start': {'line': 0, 'character': 0},
    'end': {'line': 0, 'character': 0},
  };
  send({
    'method': 'dart/textDocument/publishOutline',
    'params': {
      'uri': uri,
      'outline': {
        'element': {'kind': 'COMPILATION_UNIT', 'name': ''},
        'range': range,
        'children': [
          {
            'element': {'kind': 'CLASS', 'name': className},
            'range': range,
          },
        ],
      },
    },
  });
}

void _publishDiagnostics(String uri, {required bool hasError}) => send({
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
