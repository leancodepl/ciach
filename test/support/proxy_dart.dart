/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;

import 'dart_executable.dart';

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
}) {
  final proxy = File(p.join(directory.path, 'proxy.dart'))
    ..writeAsStringSync('''
import 'dart:async';
import 'dart:io';

import '${File('test/support/server_messages.dart').absolute.uri}';

const die = $die;

Future<void> main(List<String> args) async {
  final server = await Process.start('${Platform.resolvedExecutable}', args);
  server.stderr.listen(stderr.add);
  unawaited(messagesIn(server.stdout).forEach(send));
  unawaited(server.exitCode.then(exit));
  await for (final message in messagesIn(stdin)) {
    final params = message['params'];
    if (message['method'] == '$method' &&
        params is Map &&
        ${failingFile?.let((file) => "((params['textDocument'] as Map)['uri'] as String).endsWith('/$file')") ?? "const $failingLines.contains((params['position'] as Map)['line'])"}) {
      if (die) {
        stderr.writeln('Injected crash');
        exit(3);
      }
      const error = 'An error occurred while handling '
          '$method request';
      send({
        'id': message['id'],
        'error': {'code': -32001, 'message': error},
      });
      send({
        'method': 'window/logMessage',
        'params': {
          'type': 1,
          'message': '\$error: Injected failure\\n#0      injected',
        },
      });
      continue;
    }
    send(message, receiver: server.stdin);
  }
}
''');
  return writeDartProxy(directory, proxy.path);
}
