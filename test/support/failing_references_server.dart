/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;

import 'dart_executable.dart';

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
/// references request. They can use:
///
/// - `id`, the id of the request;
/// - `requests`, the number of references requests so far;
/// - `idle`, a flag for the statements to set, `false` at first;
/// - `send(message)`, which sends a message to the client;
/// - `sendStatus(analyzing: …)`, which tells the client whether the server is
///   analyzing;
/// - `sendMarker(hasError: …)`, which tells the client whether the marker in the
///   user's folder has an error.
///
/// With [version], the server reports that version in `initialize`. Without
/// [idleAtStart], it doesn't report that it is idle after it got another
/// folder. With [hoversAnswered], it fails the hover requests after that many.
String fakeServer(
  Directory dir, {
  required String onReferences,
  String? version,
  bool idleAtStart = true,
  int? hoversAnswered,
}) {
  final server = File(p.join(dir.path, 'server.dart'))
    ..writeAsStringSync('''
import 'dart:async';

import '${File('test/support/server_messages.dart').absolute.uri}';

void main() {
  var requests = 0;
  var hovers = 0;
  var idle = false;
  late String startMarker;
  late String marker;
  void sendMarker({required bool hasError}) =>
      sendDiagnostics(marker, hasError: hasError);
  serve((message) {
    final id = message['id'];
    switch (message['method']) {
      case 'initialize':
        startMarker = '\${(message['params']! as Map)['rootUri']}marker.dart';
        send({
          'id': id,
          'result': {
            'capabilities': <String, Object?>{},
            'serverInfo': ${jsonEncode(version?.let((version) => {'name': 'fake', 'version': version}))},
          },
        });
      case 'initialized':
        sendDiagnostics(startMarker, hasError: true);
        sendStatus(analyzing: false);
      case 'textDocument/didOpen':
        marker = ((message['params']! as Map)['textDocument'] as Map)['uri'] as String;
      case 'workspace/didChangeWorkspaceFolders':
        sendDiagnostics(startMarker, hasError: false);
        sendMarker(hasError: true);
        if ($idleAtStart) sendStatus(analyzing: false);
      case 'textDocument/hover':
        if (hovers++ < ${hoversAnswered ?? 'double.infinity'}) {
          send({'id': id, 'result': null});
        } else {
          send({'id': id, 'error': {'code': -32007, 'message': 'File is not being analyzed'}});
        }
      case 'textDocument/references':
        requests++;
$onReferences
    }
  });
}
''');
  return writeDartProxy(dir, server.path);
}
