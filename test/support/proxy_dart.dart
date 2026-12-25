/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// A proxy of the real analysis server that makes some requests fail, which is
/// this file run as a program, and the function that a test uses to run it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'dart_executable.dart';
import 'server_messages.dart';

/// Writes a `dart` executable to [directory] and returns its path. It runs the
/// real language server, except that requests of [method] at the zero-based
/// [failingLines] fail like the Dart server's do. With [failingFile], they fail
/// for that file instead. With [die], the server exits at such a request.
String proxyDart(
  Directory directory, {
  bool die = false,
  Set<int> failingLines = const {0},
  String? failingFile,
  String method = 'textDocument/references',
}) => writeDartProxy(
  directory,
  p.absolute('test', 'support', 'proxy_dart.dart'),
  arguments: [
    jsonEncode({
      'die': die,
      'failingLines': failingLines.toList(),
      'failingFile': failingFile,
      'method': method,
    }),
  ],
);

Future<void> main(List<String> args) async {
  final options = jsonDecode(args.first) as Map<String, Object?>;
  final method = options['method']! as String;
  final failingLines = options['failingLines']! as List<Object?>;
  final failingFile = options['failingFile'] as String?;

  bool fails(Map<String, Object?> message) => switch (message) {
    _ when message['method'] != method => false,
    {'params': {'textDocument': {'uri': final String uri}}}
        when failingFile != null =>
      uri.endsWith('/$failingFile'),
    {'params': {'position': {'line': final int line}}} => failingLines.contains(
      line,
    ),
    _ => false,
  };

  final server = await Process.start(
    Platform.resolvedExecutable,
    args.sublist(1),
  );
  server.stderr.listen(stderr.add);
  unawaited(messagesIn(server.stdout).forEach(send));
  unawaited(server.exitCode.then(exit));
  await for (final message in messagesIn(stdin)) {
    if (!fails(message)) {
      send(message, receiver: server.stdin);
      continue;
    }
    if (options['die']! as bool) {
      stderr.writeln('Injected crash');
      exit(3);
    }
    final error = 'An error occurred while handling $method request';
    send({
      'id': message['id'],
      'error': {'code': -32001, 'message': error},
    });
    send({
      'method': 'window/logMessage',
      'params': {
        'type': 1,
        'message': '$error: Injected failure\n#0      injected',
      },
    });
  }
}
