/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/source/symbols.dart';
import 'package:pro_lsp/pro_lsp.dart' show DocumentSymbol, Range, SymbolKind;
import 'package:test/test.dart';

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
    expect(
      [
        constructorName('Foo.named', 'Foo'),
        constructorName('Foo', 'Foo'),
        constructorName('', 'Foo'),
        constructorName('_Foo._internal', '_Foo'),
        constructorName('named', null),
      ],
      ['named', 'new', 'new', '_internal', 'named'],
    );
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

      expect(
        [
          for (final detail in [null, '', '()', '( )', '(int a)'])
            withDetail(detail).hasNoParameters,
        ],
        [true, true, true, true, false],
      );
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
      expect(symbolNamedAt([box], const .new(line: 0, character: 6)), box);
    });

    test('finds a member by the start of its name', () {
      expect(symbolNamedAt([box], const .new(line: 1, character: 7)), open);
    });

    test('is null for a position inside a symbol but not at a name', () {
      expect(symbolNamedAt([box], const .new(line: 1, character: 3)), isNull);
    });
  });
}
