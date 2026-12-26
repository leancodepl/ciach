/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/source/syntax_rules.dart';
import 'package:pro_lsp/pro_lsp.dart' show Range;
import 'package:test/test.dart';

import '../support/parsed_file.dart';

void main() {
  bool isExternal(ParsedFile file, String name) {
    final start = file.positionOf(name);
    final range = Range(start: start, end: start);
    return file.sources.isExternalField(
      .new(
        uri: File(file.path).uri,
        path: file.path,
        symbol: .new(
          name: name,
          kind: .field,
          range: range,
          selectionRange: range,
        ),
        outline: .new(
          element: .new(kind: .field, name: name),
          range: range,
          codeRange: range,
          children: const [],
        ),
        container: 'Type',
        isEnumValue: false,
        isPreventInstantiationCtor: false,
      ),
    );
  }

  test('`isExternalField` is true only for an `external` field', () {
    final file = ParsedFile('''
class Point extends Struct {
  @Int32()
  external int one;
  external int two, three;
  external static int four;
  int external_ = 0;
}
class Box({final int five}) {}
class Bag({final int six});
''');
    const expected = {
      'one': true,
      'two': true,
      'three': true,
      'four': true,
      'external_': false,
      'five': false,
      'six': false,
    };
    expect({
      for (final name in expected.keys) name: isExternal(file, name),
    }, expected);
  });

  test('`isExternalField` is true in a file with an unclosed bracket', () {
    expect(isExternal(.new('class A { int one = (; }'), 'one'), isTrue);
  });
}
