/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@TestOn('!windows')
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/temp_package.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('ciach_slow_start_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Returns the path of a `dart` executable that runs the real analysis
  /// server, but passes the change of the workspace folders on a second late.
  String slowDart() {
    final proxy = File(p.join(tmp.path, 'proxy.dart'))
      ..writeAsStringSync('''
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final server = await Process.start('${Platform.resolvedExecutable}', args);
  server.stdout.listen(stdout.add);
  server.stderr.listen(stderr.add);
  server.exitCode.then(exit);
  await for (final chunk in stdin) {
    final text = latin1.decode(chunk);
    final method = text.indexOf('workspace/didChangeWorkspaceFolders');
    if (method < 0) {
      server.stdin.add(chunk);
    } else {
      final start = text.lastIndexOf('Content-Length', method);
      server.stdin.add(chunk.sublist(0, start));
      await server.stdin.flush();
      await Future<void>.delayed(const Duration(seconds: 1));
      server.stdin.add(chunk.sublist(start));
    }
    await server.stdin.flush();
  }
}
''');
    final script = File(p.join(tmp.path, 'dart'))
      ..writeAsStringSync(
        '#!/bin/sh\nexec "${Platform.resolvedExecutable}" "${proxy.path}" "\$@"\n',
      );
    Process.runSync('chmod', ['+x', script.path]);
    return script.path;
  }

  test(
    'code is not reported as unused when the server is slow to get the workspace folder',
    () async {
      final package = writeTempPackage('pkg', {
        'analysis_options.yaml': '''
linter:
  rules:
    - prefer_const_constructors
''',
        'lib/used.dart': '''
void used() {}
void unused() {}
''',
        'bin/main.dart': '''
import 'package:pkg/used.dart';

void main() => used();
''',
      });

      final result = await Ciach(
        .new(rootPath: package.path, dartExecutable: slowDart()),
      ).run();

      expect(result.unused.map((d) => d.name), ['unused']);
    },
  );
}
