/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// A proxy of the real analysis server that alters some requests, which is this
/// file run as a program, and the function that a test uses to run it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'dart_executable.dart';
import 'server_messages.dart';

/// What the server of [proxyDart] does at a request that it alters.
enum AlteredRequest {
  /// Fails the request like the Dart server does.
  fail,

  /// Exits.
  die,

  /// Answers `null`.
  answerNull,

  /// Answers that there are no references, and reports that the marker has no
  /// errors, like the Dart server does when it restarts the analysis. Only
  /// the first server that the executable starts does so.
  restart,
}

/// Writes a `dart` executable to [directory] and returns its path. It runs the
/// real language server, except that it does [altered] at the requests of
/// [method] at the zero-based [failingLines]. With [failingFile], it does so at
/// the requests for that file instead. With [AlteredRequest.restart], the
/// server creates the file `restarted` in [directory] when it restarts.
String proxyDart(
  Directory directory, {
  AlteredRequest altered = .fail,
  Set<int> failingLines = const {0},
  String? failingFile,
  String method = 'textDocument/references',
}) => writeDartProxy(
  directory,
  p.absolute('test', 'support', 'proxy_dart.dart'),
  arguments: [
    jsonEncode({
      'altered': altered.name,
      'restarted': p.join(directory.path, 'restarted'),
      'failingLines': failingLines.toList(),
      'failingFile': failingFile,
      'method': method,
    }),
  ],
);

Future<void> main(List<String> args) async {
  final options = jsonDecode(args.first) as Map<String, Object?>;
  final altered = AlteredRequest.values.byName(options['altered']! as String);
  final restarted = File(options['restarted']! as String);
  final method = options['method']! as String;
  final failingLines = options['failingLines']! as List<Object?>;
  final failingFile = options['failingFile'] as String?;

  bool isAltered(Map<String, Object?> message) => switch (message) {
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
  final restarts = altered == .restart && !restarted.existsSync();
  String? marker;
  await for (final message in messagesIn(stdin)) {
    // The client opens the marker first.
    if (message case {
      'method': 'textDocument/didOpen',
      'params': {'textDocument': {'uri': final String uri}},
    }) {
      marker ??= uri;
    }
    if (!isAltered(message) || altered == .restart && !restarts) {
      send(message, receiver: server.stdin);
      continue;
    }
    final id = message['id'];
    switch (altered) {
      case .fail:
        final error = 'An error occurred while handling $method request';
        send({
          'id': id,
          'error': {'code': -32001, 'message': error},
        });
        send({
          'method': 'window/logMessage',
          'params': {
            'type': 1,
            'message': '$error: Injected failure\n#0      injected',
          },
        });
      case .die:
        stderr.writeln('Injected crash');
        exit(3);
      case .answerNull:
        send({'id': id, 'result': null});
      case .restart:
        restarted.createSync();
        send({'id': id, 'result': <Object?>[]});
        sendDiagnostics(marker!, hasError: false);
    }
  }
}
