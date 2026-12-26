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
///   analyzing.
///
/// With [version], the server reports that version in `initialize`.
String fakeServer(
  Directory dir, {
  required String onReferences,
  String? version,
}) {
  final server = File(p.join(dir.path, 'server.dart'))
    ..writeAsStringSync('''
import 'dart:async';

import '${File('test/support/server_messages.dart').absolute.uri}';

void main() {
  var requests = 0;
  var idle = false;
  serve((message) {
    final id = message['id'];
    switch (message['method']) {
      case 'initialize':
        send({
          'id': id,
          'result': {
            'capabilities': <String, Object?>{},
            'serverInfo': ${jsonEncode(version?.let((version) => {'name': 'fake', 'version': version}))},
          },
        });
      case 'textDocument/references':
        requests++;
$onReferences
    }
  });
}
''');
  return writeDartProxy(dir, server.path);
}
