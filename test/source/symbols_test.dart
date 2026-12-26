/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:pro_lsp/pro_lsp.dart' show DocumentSymbol, Range, SymbolKind;
import 'package:test/scaffolding.dart';

Range _range(int l1, int c1, int l2, int c2) => .new(
  start: .new(line: l1, character: c1),
  end: .new(line: l2, character: c2),
);

DocumentSymbol _symbol(
  String name, {
  SymbolKind kind = .method,
  String? detail,
  Range? range,
  Range? selectionRange,
  List<DocumentSymbol>? children,
}) => .new(
  name: name,
  kind: kind,
  detail: detail,
  range: range ?? _range(0, 0, 0, 0),
  selectionRange: selectionRange ?? _range(0, 0, 0, 0),
  children: children,
);

void main() {
  test('`constructorName` names a constructor without its class', () {
    const expected = {
      ('Foo.named', 'Foo'): 'named',
      ('Foo', 'Foo'): 'new',
      ('', 'Foo'): 'new',
      ('_Foo._internal', '_Foo'): '_internal',
      ('named', null): 'named',
    };
    check({
      for (final (name, container) in expected.keys)
        (name, container): constructorName(name, container),
    }).deepEquals(expected);
  });

  test(
    '`hasNoParameters` treats a missing or empty detail as no parameters',
    () {
      const expected = {
        null: true,
        '': true,
        '()': true,
        '( )': true,
        '(int a)': false,
      };
      check({
        for (final detail in expected.keys)
          detail: _symbol('f', detail: detail).hasNoParameters,
      }).deepEquals(expected);
    },
  );

  test('`symbolNamedAt` finds a symbol by the start of its name', () {
    // class Box {
    //   void open() {}
    // }
    final box = _symbol(
      'Box',
      kind: .class$,
      range: _range(0, 0, 2, 1),
      selectionRange: _range(0, 6, 0, 9),
      children: [
        _symbol(
          'open',
          range: _range(1, 2, 1, 16),
          selectionRange: _range(1, 7, 1, 11),
        ),
      ],
    );

    const expected = {(0, 6): 'Box', (1, 7): 'open', (1, 3): null};
    check({
      for (final (line, character) in expected.keys)
        (line, character): symbolNamedAt([
          box,
        ], .new(line: line, character: character))?.name,
    }).deepEquals(expected);
  });

  test('`isUnaryOperator` holds for an operator without parameters only', () {
    const expected = {
      ('-', '()'): true,
      ('-', '(Vector other)'): false,
      ('reset', '()'): false,
    };
    check({
      for (final (name, detail) in expected.keys)
        (name, detail): _symbol(name, detail: detail).isUnaryOperator,
    }).deepEquals(expected);
  });

  test(
    '`isPrivateConstructor` holds for a constructor with a private name only',
    () {
      const expected = {
        ('Foo._', SymbolKind.constructor): true,
        ('Foo._named', SymbolKind.constructor): true,
        ('Foo.named', SymbolKind.constructor): false,
        ('_Foo', SymbolKind.constructor): false,
        ('_reset', SymbolKind.method): false,
      };
      check({
        for (final (name, kind) in expected.keys)
          (name, kind): _symbol(name, kind: kind).isPrivateConstructor,
      }).deepEquals(expected);
    },
  );

  test('`isPrivateName` reads the segment after the last `.`', () {
    const expected = {
      '_reset': true,
      'Foo._bar': true,
      '_Foo.bar': false,
      'Foo': false,
    };
    check({
      for (final name in expected.keys) name: isPrivateName(name),
    }).deepEquals(expected);
  });
}
