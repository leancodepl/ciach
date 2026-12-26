/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@TestOn('!windows')
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/dart_executable.dart';
import '../support/server_messages.dart';
import '../support/temp_package.dart';

void main() {
  test('requests the references of each function once', () async {
    // The functions have an optional parameter that no call passes.
    final root = writeTempPackage('reuse', {
      'lib/a.dart': '''
void f0({int x = 1}) => print(x);
void f1({int x = 1}) => print(x);
void f2({int x = 1}) => print(x);
''',
      'bin/main.dart': '''
import 'package:reuse/a.dart';

void main() {
  f0();
  f1();
  f2();
}
''',
    }).path;
    final log = File(p.join(root, 'requests.log'));
    final dart = writeDartExecutable(
      .new(root),
      'tee "${log.path}" | "${Platform.resolvedExecutable}" "\$@"',
    );

    final result = await Ciach(
      .new(rootPath: root, dartExecutable: dart),
    ).run();

    check(
      result.unused,
    ).qualifiedNames.unorderedEquals(['f0.x', 'f1.x', 'f2.x']);
    final requests = [
      await for (final message in messagesIn(log.openRead()))
        if (message['method'] == 'textDocument/references')
          jsonEncode(message['params']),
    ];
    check(requests)
      ..isNotEmpty
      ..deepEquals(requests.toSet().toList());
  });
}
