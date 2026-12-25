/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Position, Range, SymbolKind;
import 'package:test/scaffolding.dart';

Range _range(int l1, int c1, int l2, int c2) => .new(
  start: .new(line: l1, character: c1),
  end: .new(line: l2, character: c2),
);

DocumentSymbol _symbol(
  String name, {
  SymbolKind kind = .method,
  String? detail,
  required Range range,
  required Range selectionRange,
  List<DocumentSymbol>? children,
}) => .new(
  name: name,
  kind: kind,
  detail: detail,
  range: range,
  selectionRange: selectionRange,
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
      DocumentSymbol withDetail(String? detail) => _symbol(
        'Foo._',
        kind: .constructor,
        detail: detail,
        range: _range(1, 2, 1, 10),
        selectionRange: _range(1, 2, 1, 7),
      );

      const expected = {
        null: true,
        '': true,
        '()': true,
        '( )': true,
        '(int a)': false,
      };
      check({
        for (final detail in expected.keys)
          detail: withDetail(detail).hasNoParameters,
      }).deepEquals(expected);
    },
  );

  group('symbolNamedAt', () {
    // class Box {
    //   void open() {}
    // }
    final open = _symbol(
      'open',
      range: _range(1, 2, 1, 16),
      selectionRange: _range(1, 7, 1, 11),
    );
    final box = _symbol(
      'Box',
      kind: .class$,
      range: _range(0, 0, 2, 1),
      selectionRange: _range(0, 6, 0, 9),
      children: [open],
    );

    test('finds a top-level symbol by the start of its name', () {
      check(
        symbolNamedAt([box], const .new(line: 0, character: 6)),
      ).equals(box);
    });

    test('finds a member by the start of its name', () {
      check(
        symbolNamedAt([box], const .new(line: 1, character: 7)),
      ).equals(open);
    });

    test('is null for a position inside a symbol but not at a name', () {
      check(symbolNamedAt([box], const .new(line: 1, character: 3))).isNull;
    });
  });

  test('`isUnaryOperator` holds for an operator without parameters only', () {
    DocumentSymbol method(String name, String detail) => _symbol(
      name,
      detail: detail,
      range: _range(0, 0, 0, 20),
      selectionRange: _range(0, 9, 0, 10),
    );

    const expected = {
      ('-', '()'): true,
      ('-', '(Vector other)'): false,
      ('reset', '()'): false,
    };
    check({
      for (final (name, detail) in expected.keys)
        (name, detail): method(name, detail).isUnaryOperator,
    }).deepEquals(expected);
  });

  test(
    '`isPrivateConstructor` holds for a constructor with a private name only',
    () {
      DocumentSymbol symbol(String name, SymbolKind kind) => _symbol(
        name,
        kind: kind,
        range: _range(0, 0, 0, 20),
        selectionRange: _range(0, 2, 0, 6),
      );

      const expected = {
        ('Foo._', SymbolKind.constructor): true,
        ('Foo._named', SymbolKind.constructor): true,
        ('Foo.named', SymbolKind.constructor): false,
        ('_Foo', SymbolKind.constructor): false,
        ('_reset', SymbolKind.method): false,
      };
      check({
        for (final (name, kind) in expected.keys)
          (name, kind): symbol(name, kind).isPrivateConstructor,
      }).deepEquals(expected);
    },
  );

  test('`within` holds from the start of the range to its end', () {
    // Starts at line 1, character 4, and ends at line 3, character 0.
    final symbol = _symbol(
      'open',
      range: _range(1, 4, 3, 0),
      selectionRange: _range(1, 9, 1, 13),
    );

    const expected = {
      (0, 9): false,
      (1, 3): false,
      (1, 4): true,
      (2, 0): true,
      (3, 0): true,
      (3, 1): false,
    };
    check({
      for (final (line, character) in expected.keys)
        (line, character): Position(
          line: line,
          character: character,
        ).within(symbol),
    }).deepEquals(expected);
  });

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
