/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Position, Range, SelectionRange;
import 'package:test/test.dart';

/// `isExternalField`, against node chains shaped like the server's.
void main() {
  late Directory tempDir;
  late String path;
  late SourceIndex sources;

  setUp(() {
    tempDir = .systemTemp.createTempSync('ciach_syntax_test_');
    path = p.join(tempDir.path, 'a.dart');
    sources = .new();
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  Position at(int line, int character) =>
      .new(line: line, character: character);

  Range range(int l1, int c1, int l2, int c2) =>
      .new(start: at(l1, c1), end: at(l2, c2));

  /// A chain of nodes, innermost first.
  SelectionRange chain(List<Range> ranges) {
    SelectionRange? node;
    for (final r in ranges.reversed) {
      node = .new(range: r, parent: node);
    }
    return node!;
  }

  SemanticToken token(
    int line,
    int character,
    String text,
    String type, {
    Set<String> modifiers = const {},
  }) => .new(
    line: line,
    character: character,
    length: text.length,
    type: type,
    modifiers: modifiers,
    text: text,
  );

  /// Loads [source] into [sources] with the given tokens and node chains.
  void load(
    String source,
    List<SemanticToken> tokens,
    Map<Position, SelectionRange> nodes,
  ) {
    File(path).writeAsStringSync(source);
    sources
      ..cacheLines(path, source.split('\n'))
      ..cacheSemanticTokens(path, tokens);
    for (final MapEntry(key: position, value: node) in nodes.entries) {
      sources.cacheSelectionRange(path, position, node);
    }
  }

  const source = '''
class Point extends Struct {
  external int x;
  int y = 0;
}
class Box({final int z}) {}
class Bag({final int z});
''';
  final tokens = [
    token(1, 2, 'external', 'keyword'),
    token(1, 11, 'int', 'class'),
    token(2, 2, 'int', 'class'),
    token(4, 11, 'final', 'keyword'),
    token(5, 11, 'final', 'keyword'),
  ];
  final file = range(0, 0, 6, 0);

  bool isExternal(Range type, Position name) => sources.isExternalField(
    .new(
      uri: File(path).uri,
      path: path,
      symbol: .new(
        name: 'field',
        kind: .field,
        range: .new(start: name, end: name),
        selectionRange: .new(start: name, end: name),
      ),
      outline: .new(
        element: const .new(kind: .field, name: 'field'),
        range: type,
        codeRange: type,
        children: const [],
      ),
      container: 'Type',
      containerSymbol: .new(
        name: 'Type',
        kind: .class$,
        range: type,
        selectionRange: range(type.start.line, 6, type.start.line, 9),
      ),
      isEnumValue: false,
      isPreventInstantiationCtor: false,
    ),
  );

  final point = range(0, 0, 3, 1);

  test('reads the keyword of a field in the class body', () {
    // Dart 3.10 sends no node for the class body between the two.
    load(source, tokens, {
      at(1, 15): chain([range(1, 15, 1, 16), range(1, 2, 1, 17), point, file]),
      at(2, 6): chain([range(2, 6, 2, 11), range(2, 2, 2, 12), point, file]),
    });
    expect(isExternal(point, at(1, 15)), isTrue);
    expect(isExternal(point, at(2, 6)), isFalse);
  });

  test('is false for a declaring parameter', () {
    final box = range(4, 0, 4, 27);
    final bag = range(5, 0, 5, 25);
    load(source, tokens, {
      at(4, 21): chain([range(4, 11, 4, 22), range(4, 9, 4, 24), box, file]),
      at(5, 21): chain([range(5, 11, 5, 22), range(5, 9, 5, 24), bag, file]),
    });
    expect(isExternal(box, at(4, 21)), isFalse);
    expect(isExternal(bag, at(5, 21)), isFalse);
  });

  test('is true when the selection range is unknown', () {
    load(source, tokens, const {});
    expect(isExternal(point, at(2, 6)), isTrue);
  });
}
