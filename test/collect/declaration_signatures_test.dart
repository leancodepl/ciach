/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/collect/declaration_signatures.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_server.dart';
import '../support/temp_dir.dart';

void main() {
  late LspClient client;
  late String path;
  late Outline unit;

  setUpAll(() async {
    final tempDir = createTempDir();
    path = p.join(tempDir.path, 'a.dart');
    const source = '''
int typed(String s) => 0;
untyped() => 0;
void callBack(cb) {}
dynamic dynamicReturn() => 0;
Function closure() => () {};
void Function() typedClosure() => () {};
T generic<T>() => throw 0;
final inferred = [1];
dynamic dynamicVariable = 0;
int typedVariable = 0;
typedef Maybe = int?;
Maybe aliasVariable;
int Function()? callbackVariable;
int? Function() callbackToNullable = () => null;
class Box<T> {
  int get size => 0;
}
''';
    File(path).writeAsStringSync(source);
    client = await startServer(tempDir)
      ..didOpen(File(path).uri, source);
    unit = await client.outline(File(path).uri);
  });

  Outline declaration(String name) =>
      unit.descendants.firstWhere((node) => node.element.name == name);

  Outline? ownerOf(String name) => unit.children.firstWhereOrNull(
    (node) => node.children.any((member) => member.element.name == name),
  );

  test(
    '`of` joins the outline text of a function and gives the inferred type of a variable without one',
    () async {
      final signatures = DeclarationSignatures(client);
      const expected = {
        'typed': '(String s) int',
        'inferred': 'List<int> inferred',
        'typedVariable': 'int',
      };
      check({
        for (final name in expected.keys)
          name: await signatures.of(path, declaration(name).element),
      }).deepEquals(expected);
    },
  );

  test(
    '`letsCallerReceiveAnyType` holds for `dynamic`, a bare `Function`, a type parameter, a member of a generic class and an untyped function or parameter',
    () async {
      final signatures = DeclarationSignatures(client);
      const expected = {
        'typed': false,
        'untyped': true,
        'callBack': true,
        'dynamicReturn': true,
        'closure': true,
        'typedClosure': false,
        'generic': true,
        'dynamicVariable': true,
        'typedVariable': false,
        'size': true,
      };
      check({
        for (final name in expected.keys)
          name: await signatures.letsCallerReceiveAnyType(
            path,
            declaration(name),
            ownerOf(name),
            await signatures.of(path, declaration(name).element),
          ),
      }).deepEquals(expected);
    },
  );

  test('`isNullable` reads the type that the server resolves', () async {
    final signatures = DeclarationSignatures(client);
    const expected = {
      'inferred': false,
      'dynamicVariable': true,
      'typedVariable': false,
      'aliasVariable': true,
      'callbackVariable': true,
      'callbackToNullable': false,
    };
    check({
      for (final name in expected.keys)
        name: await signatures.isNullable(path, declaration(name).element),
    }).deepEquals(expected);
  });
}
