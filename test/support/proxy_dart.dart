/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;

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
import 'dart:convert';
import 'dart:io';

const die = $die;

/// Splits a Content-Length-framed stream into message bodies.
Stream<String> frames(Stream<List<int>> input) async* {
  var buffer = <int>[];
  await for (final chunk in input) {
    buffer.addAll(chunk);
    while (true) {
      final text = latin1.decode(buffer);
      final headerEnd = text.indexOf('\\r\\n\\r\\n');
      if (headerEnd < 0) break;
      final length = int.parse(
        RegExp(r'Content-Length: (\\d+)').firstMatch(text)!.group(1)!,
      );
      final start = headerEnd + 4;
      if (buffer.length < start + length) break;
      yield utf8.decode(buffer.sublist(start, start + length));
      buffer = buffer.sublist(start + length);
    }
  }
}

void send(IOSink sink, String body) {
  final bytes = utf8.encode(body);
  sink.add(utf8.encode('Content-Length: \${bytes.length}\\r\\n\\r\\n'));
  sink.add(bytes);
}

Future<void> main(List<String> args) async {
  final server = await Process.start(${_quoted(Platform.resolvedExecutable)}, args);
  server.stderr.listen(stderr.add);
  unawaited(frames(server.stdout).forEach((body) => send(stdout, body)));
  unawaited(server.exitCode.then(exit));
  await for (final body in frames(stdin)) {
    final message = jsonDecode(body) as Map<String, Object?>;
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
      send(stdout, jsonEncode({
        'jsonrpc': '2.0',
        'id': message['id'],
        'error': {'code': -32001, 'message': error},
      }));
      send(stdout, jsonEncode({
        'jsonrpc': '2.0',
        'method': 'window/logMessage',
        'params': {
          'type': 1,
          'message': '\$error: Injected failure\\n#0      injected',
        },
      }));
      continue;
    }
    send(server.stdin, body);
  }
}
''');
  final script = File(p.join(directory.path, 'dart'))
    ..writeAsStringSync('''
#!/bin/sh
exec ${_quoted(Platform.resolvedExecutable)} ${_quoted(proxy.path)} "\$@"
''');
  Process.runSync('chmod', ['+x', script.path]);
  return script.path;
}

String _quoted(String path) => "'${path.replaceAll("'", r"'\''")}'";
