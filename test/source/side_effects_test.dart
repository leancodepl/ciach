/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/arguments.dart';
import 'package:ciach/src/source/side_effects.dart';
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';

/// Checks expressions and fields with the semantic tokens of a real analysis
/// server.
void main() {
  late Directory tempDir;
  late LspClient client;

  setUpAll(() async {
    tempDir = .systemTemp.createTempSync('ciach_side_effects_');
    client = await LspClient.start();
    await client.initialize(tempDir.uri);
    await client.waitForAnalysisComplete();
  });

  tearDownAll(() async {
    await client.dispose();
    tempDir.deleteSync(recursive: true);
  });

  /// Returns [source] with the semantic tokens of the server.
  Future<ParsedFile> index(String source) async {
    final file = ParsedFile(source);
    client.didOpen(File(file.path).uri, source);
    await file.sources.semanticTokensOf(client, file.path);
    return file;
  }

  test('`hasNoSideEffect` is true for values that run no code', () async {
    const expected = {
      '1': true,
      '-1.5': true,
      'true': true,
      'null': true,
      "'a' /* ( */ 'b'": true,
      r"'$p'": false,
      '-p': false,
      '1 + 1': false,
      '(1)': true,
      'p': true,
      'variable': false,
      'getter': false,
      'E.a': true,
      'math.Point': true,
      'math.pi': false,
      'List<int>': true,
      'C.new': true,
      'C.named': true,
      'C.method': true,
      'C.field': false,
      'print': true,
      'generic<int>': true,
      'unknown': false,
      '() => variable': true,
      '(int x) { print(x); }': true,
      'C()': false,
      'call()': false,
      'p.length': false,
      'call().hashCode': false,
      'const C()': true,
      'const [variable]': true,
      '[1, p, C.method]': true,
      '[call()]': false,
      '[...p]': false,
      '[if (p) 1]': false,
      '<int>{1, 2}': true,
      '{p}': false,
      '{const C()}': false,
      '{[p]}': true,
      '{(1, p)}': false,
      '{1: p}': true,
      '{p: 1}': false,
      '(1, a: p)': true,
      '(1, a: call())': false,
      'p as int': false,
      'throw p': false,
      'named: p': true,
      'named: call()': false,
    };
    final results = <String, bool>{};
    for (final argument in expected.keys) {
      final file = await index('''
import 'dart:math' as math;
enum E { a }
class C {
  const C();
  const C.named();
  static int field = 0;
  static void method() {}
}
var variable = 0;
int get getter => 0;
dynamic call() => 0;
T generic<T>(T a) => a;
void f(Object? x, {Object? named}) {}
void use(dynamic p) => f($argument);
''');
      final call = file.sources.argumentsOf(
        file.reference('f', after: 'void use'),
      )!;
      results[argument] = file.sources.hasNoSideEffect(
        file.path,
        call.list.entries.single,
      );
    }
    check(results).deepEquals(expected);
  });

  test(
    '`mayHaveEffectOnCreation` is true for the initializer of an instance field that may do more than make a value',
    () async {
      const expected = {
        'class C { int x = call(); }': true,
        'class C { int x = 1; }': false,
        'class C { int? x; }': false,
        'class C { late int x = call(); }': false,
        'class C { static int x = call(); }': false,
        'class C { C(); final int x = call(); }': true,
        'class C { const C(); final int x = zero; }': false,
        'class C { const factory C() = D; final int x = call(); }': true,
        'class const C() { final int x = zero; }': false,
        'class C() { final int x = call(); }': true,
        'mixin M { int x = call(); }': true,
        'enum E { a; final int x = zero; }': false,
        'int x = call();': false,
      };
      final results = <String, bool>{};
      for (final declaration in expected.keys) {
        final file = await index('$declaration int call() => 0;');
        results[declaration] = file.sources.mayHaveEffectOnCreation((
          path: file.path,
          name: file.reference('x').range.start,
        ));
      }
      check(results).deepEquals(expected);
    },
  );
}
