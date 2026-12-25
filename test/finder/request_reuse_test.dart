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
    final dart = File(p.join(root, 'dart'))
      ..writeAsStringSync(
        '#!/bin/sh\ntee "${log.path}" | "${Platform.resolvedExecutable}" "\$@"\n',
      );
    Process.runSync('chmod', ['+x', dart.path]);

    final result = await Ciach(
      .new(rootPath: root, dartExecutable: dart.path),
    ).run();

    check(
      result.unused,
    ).qualifiedNames.unorderedEquals(['f0.x', 'f1.x', 'f2.x']);
    final requests = _referencesRequestsIn(log.readAsBytesSync()).toList();
    check(requests)
      ..isNotEmpty
      ..deepEquals(requests.toSet().toList());
  });
}

/// The parameters, as JSON, of each references request in [log], which holds
/// what a client wrote to the server.
Iterable<String> _referencesRequestsIn(List<int> log) sync* {
  const separator = '\r\n\r\n';
  final text = latin1.decode(log);
  var start = 0;
  while (true) {
    final headerEnd = text.indexOf(separator, start);
    if (headerEnd < 0) {
      return;
    }
    final length = int.parse(
      text.substring(start, headerEnd).split('Content-Length: ').last.trim(),
    );
    final bodyStart = headerEnd + separator.length;
    start = bodyStart + length;
    final message =
        jsonDecode(utf8.decode(log.sublist(bodyStart, start)))
            as Map<String, Object?>;
    if (message['method'] == 'textDocument/references') {
      yield jsonEncode(message['params']);
    }
  }
}
