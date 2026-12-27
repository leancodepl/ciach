/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// The messages of an analysis server, for the programs that stand in for one.
/// A server that a test writes to a temporary directory imports this file by its
/// path, so this file may import only `dart:` libraries.
library;

import 'dart:convert';
import 'dart:io';

/// Calls [handle] for each message from the client, and answers the requests to
/// shut down and to exit.
Future<void> serve(void Function(Map<String, Object?> message) handle) async {
  await for (final message in messagesIn(stdin)) {
    handle(message);
    switch (message['method']) {
      case 'shutdown':
        send({'id': message['id'], 'result': null});
      case 'exit':
        exit(0);
    }
  }
}

/// Sends [message] to [receiver], or else to the client.
void send(Map<String, Object?> message, {IOSink? receiver}) {
  final body = utf8.encode(jsonEncode({'jsonrpc': '2.0', ...message}));
  (receiver ?? stdout)
    ..add(utf8.encode('Content-Length: ${body.length}\r\n\r\n'))
    ..add(body);
}

/// Tells the client whether the server is [analyzing].
void sendStatus({required bool analyzing}) => send({
  'method': r'$/analyzerStatus',
  'params': {'isAnalyzing': analyzing},
});

/// Tells the client whether the file at [uri] has an error.
void sendDiagnostics(String uri, {required bool hasError}) => send({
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

/// Returns the messages in [input], each of which follows a header with its
/// length.
Stream<Map<String, Object?>> messagesIn(Stream<List<int>> input) async* {
  const separator = '\r\n\r\n';
  var buffer = <int>[];
  await for (final chunk in input) {
    buffer.addAll(chunk);
    while (true) {
      final text = latin1.decode(buffer);
      final headerEnd = text.indexOf(separator);
      if (headerEnd < 0) {
        break;
      }
      final length = int.parse(
        RegExp(
          r'Content-Length: (?<length>\d+)',
        ).firstMatch(text)!.namedGroup('length')!,
      );
      final start = headerEnd + separator.length;
      final end = start + length;
      if (buffer.length < end) {
        break;
      }
      yield jsonDecode(utf8.decode(buffer.sublist(start, end)))
          as Map<String, Object?>;
      buffer = buffer.sublist(end);
    }
  }
}
