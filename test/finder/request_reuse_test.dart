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

import '../support/temp_package.dart';

void main() {
  /// The unused declarations in a package with [files], and every request that
  /// the scan sent for them, by its method and parameters.
  Future<
    ({Set<String> unused, List<({String method, String params})> requests})
  >
  scan(Map<String, String> files) async {
    final root = writeTempPackage('reuse', files).path;
    final log = File(p.join(root, 'requests.log'));
    final dart = File(p.join(root, 'dart'))
      ..writeAsStringSync(
        '#!/bin/sh\ntee "${log.path}" | "${Platform.resolvedExecutable}" "\$@"\n',
      );
    Process.runSync('chmod', ['+x', dart.path]);
    final result = await Ciach(
      .new(rootPath: root, dartExecutable: dart.path),
    ).run();
    return (
      unused: {for (final finding in result.unused) finding.qualifiedName},
      requests: _requestsIn(log.readAsBytesSync()).toList(),
    );
  }

  /// A package that declares [count] functions with an optional parameter that
  /// no call passes, and calls each of them in `bin/main.dart`.
  Map<String, String> functions(int count) => {
    'lib/a.dart': [
      for (var i = 0; i < count; i++) 'void f$i({int x = 1}) => print(x);\n',
    ].join(),
    'bin/main.dart':
        '''
import 'package:reuse/a.dart';

void main() {
${[for (var i = 0; i < count; i++) '  f$i();\n'].join()}}
''',
  };

  test('requests the references of each function once', () async {
    final (:unused, :requests) = await scan(functions(3));

    check(unused).deepEquals({'f0.x', 'f1.x', 'f2.x'});
    final references = [
      for (final request in requests)
        if (request.method == 'textDocument/references') request.params,
    ];
    check(references)
      ..isNotEmpty
      ..has('toSet()', (l) => l.toSet()).length.equals(references.length);
  });

  test(
    'requests the syntax of a file as often for eight functions as for two',
    () async {
      Future<int> syntaxRequests(int count) async {
        final (:unused, :requests) = await scan(functions(count));
        check(unused).length.equals(count);
        return requests
            .where((r) => r.method == 'textDocument/selectionRange')
            .where((r) => r.params.contains('bin/main.dart'))
            .length;
      }

      check(await syntaxRequests(8)).equals(await syntaxRequests(2));
    },
  );
}

/// The method and the parameters of each message in [log], which holds what a
/// client wrote to the server.
Iterable<({String method, String params})> _requestsIn(List<int> log) sync* {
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
    if (message['method'] case final String method) {
      yield (method: method, params: jsonEncode(message['params']));
    }
  }
}
