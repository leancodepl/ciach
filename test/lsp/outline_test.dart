import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/serialization.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:test/scaffolding.dart';

Map<String, Object?> range(int l1, int c1, int l2, int c2) => {
  'start': {'line': l1, 'character': c1},
  'end': {'line': l2, 'character': c2},
};

void main() {
  group('Outline.fromJson', () {
    // As the server publishes it for:
    //
    //   /// Doc.
    //   @Deprecated('x')
    //   class Foo {
    //     /// Field doc.
    //     final int a;
    //   }
    final json = <String, Object?>{
      'element': {'kind': 'CLASS', 'name': 'Foo', 'range': range(2, 6, 2, 9)},
      'range': range(0, 0, 5, 1),
      'codeRange': range(2, 0, 5, 1),
      'children': [
        {
          'element': {
            'kind': 'FIELD',
            'name': 'a',
            'range': range(4, 12, 4, 13),
            'returnType': 'int',
          },
          'range': range(3, 2, 4, 14),
          'codeRange': range(4, 12, 4, 13),
        },
      ],
    };

    test('reads kinds, names, ranges and children', () {
      final outline = Outline.fromJson(json);
      check(outline.element.kind).equals(.class$);
      check(outline.element.name).equals('Foo');
      check(
        outline.element.range?.start,
      ).equals(const .new(line: 2, character: 6));
      check(outline.range.start).equals(const .new(line: 0, character: 0));
      check(outline.codeRange.start).equals(const .new(line: 2, character: 0));
      check(outline.hasLeadingMetadata).isTrue;

      final field = outline.children.single;
      check(field.element.kind).equals(.field);
      check(field.element.returnType).equals('int');
      check(field.range.start).equals(const .new(line: 3, character: 2));
      check(field.codeRange.end).equals(const .new(line: 4, character: 13));
      check(field.children).isEmpty;
    });

    test('lists every node depth-first, the root first', () {
      check(
        Outline.fromJson(json).descendants.map((n) => n.element.name).toList(),
      ).deepEquals(['Foo', 'a']);
    });

    test('falls back to the range when codeRange is absent', () {
      final outline = Outline.fromJson({
        'element': {'kind': 'FUNCTION', 'name': 'f'},
        'range': range(1, 0, 1, 10),
      });
      check(outline.codeRange).equals(outline.range);
      check(outline.hasLeadingMetadata).isFalse;
      check(outline.element.range).isNull;
    });

    test('keeps an unknown kind rather than failing', () {
      check(OutlineKind.fromWire('LIBRARY')).equals(.other);
      check(OutlineKind.fromWire('EXTENSION_TYPE')).equals(.extensionType);
    });
  });

  group('OutlineElement.isUnnamedExtension', () {
    OutlineElement element(String kind, String name) =>
        .new(kind: .fromWire(kind), name: name);

    test('recognizes the name the server synthesizes', () {
      check(
        element('EXTENSION', 'extension on String').isUnnamedExtension,
      ).isTrue;
      check(
        element('EXTENSION', 'extension on List<T>').isUnnamedExtension,
      ).isTrue;
    });

    test('a named extension, or another kind, is not one', () {
      check(element('EXTENSION', 'IntX').isUnnamedExtension).isFalse;
      check(element('CLASS', 'extension on String').isUnnamedExtension).isFalse;
    });
  });

  group('OutlineElement.isDeclaration', () {
    OutlineElement element(String kind) =>
        .new(kind: .fromWire(kind), name: 'test("a")');

    test('a test or test-group call is not a declaration', () {
      check(element('UNIT_TEST_TEST').isDeclaration).isFalse;
      check(element('UNIT_TEST_GROUP').isDeclaration).isFalse;
    });

    test('a method or function is a declaration', () {
      check(element('METHOD').isDeclaration).isTrue;
      check(element('FUNCTION').isDeclaration).isTrue;
    });
  });

  group('isJsonValueType', () {
    test('accepts JSON value types, nullable or parameterized', () {
      for (final type in [
        'Map<String, dynamic>',
        'List<int>?',
        'String',
        'num',
        'Object?',
        'dynamic',
        'Map<String, Object?> ',
      ]) {
        check(isJsonValueType(type), because: type).isTrue;
      }
    });

    test('rejects other types and an omitted one', () {
      for (final type in [
        'Widget',
        'MapEntry<int, int>',
        'Strings',
        '',
        null,
      ]) {
        check(isJsonValueType(type), because: '$type').isFalse;
      }
    });
  });
}
