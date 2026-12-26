import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart'
    show Location, Position, SemanticTokensLegend;
import 'package:test/scaffolding.dart';

/// The legend the Dart server sends.
const legend = SemanticTokensLegend(
  tokenTypes: [
    'annotation',
    'class',
    'comment',
    'method',
    'variable',
    'parameter',
    'enum',
    'enumMember',
    'type',
    'source',
    'property',
    'keyword',
    'label',
    'namespace',
    'boolean',
    'number',
    'string',
    'function',
    'typeParameter',
  ],
  tokenModifiers: [
    'documentation',
    'constructor',
    'declaration',
    'importPrefix',
    'instance',
    'static',
    'escape',
    'annotation',
    'control',
    'label',
    'interpolation',
    'source',
    'void',
    'wildcard',
  ],
);

int type(String name) => legend.tokenTypes.indexOf(name);
int mods(List<String> names) => names.fold(
  0,
  (bits, name) => bits | (1 << legend.tokenModifiers.indexOf(name)),
);

void main() {
  // The server's tokens for this source, relative-encoded as on the wire.
  const source = '''
/// Doc for [Foo].
@override
void f() {}
''';
  final data = <int>[
    // line 0: `/// Doc for [` — 13 chars, comment/documentation
    0, 0, 13, type('comment'), mods(['documentation']),
    // `Foo`, same line, 13 chars later — class, no modifiers
    0, 13, 3, type('class'), 0,
    // `].`
    0, 3, 2, type('comment'), mods(['documentation']),
    // line 1: `@` then `override` with the annotation modifier
    1, 0, 1, type('annotation'), 0,
    0, 1, 8, type('class'), mods(['annotation']),
    // line 2: `void` keyword, `f` declaration
    1, 0, 4, type('keyword'), mods(['void']),
    0, 5, 1, type('function'), mods(['declaration']),
  ];
  final lines = source.split('\n');

  group('decodeSemanticTokens', () {
    final tokens = decodeSemanticTokens(data, legend, lines);

    /// Returns the texts of the tokens that [data] encodes for [lines].
    Iterable<String> decodedTexts(List<int> data, List<String> lines) =>
        decodeSemanticTokens(data, legend, lines).map((t) => t.text);

    test('resolves positions, types, modifiers and text', () {
      check([
        for (final token in tokens) (token.start, token.type, token.text),
      ]).deepEquals(const [
        (Position(line: 0, character: 0), 'comment', '/// Doc for ['),
        (Position(line: 0, character: 13), 'class', 'Foo'),
        (Position(line: 0, character: 16), 'comment', '].'),
        (Position(line: 1, character: 0), 'annotation', '@'),
        (Position(line: 1, character: 1), 'class', 'override'),
        (Position(line: 2, character: 0), 'keyword', 'void'),
        (Position(line: 2, character: 5), 'function', 'f'),
      ]);
      check(tokens.map((t) => t.modifiers)).deepEquals([
        {'documentation'},
        const <String>{},
        {'documentation'},
        const <String>{},
        {'annotation'},
        {'void'},
        {'declaration'},
      ]);
    });

    test('tells doc comments, annotations and keywords apart', () {
      List<String> textsWhere(bool Function(SemanticToken token) test) => [
        for (final token in tokens)
          if (test(token)) token.text,
      ];

      check({
        'isDocComment': textsWhere((t) => t.isDocComment),
        '@override': textsWhere((t) => t.isAnnotationNamed('override')),
        '@Override': textsWhere((t) => t.isAnnotationNamed('Override')),
        'isKeyword': textsWhere((t) => t.isKeyword),
        'void': textsWhere((t) => t.isKeywordNamed('void')),
        'var': textsWhere((t) => t.isKeywordNamed('var')),
        'Foo': textsWhere((t) => t.isKeywordNamed('Foo')),
      }).deepEquals({
        'isDocComment': ['/// Doc for [', '].'],
        '@override': ['override'],
        '@Override': const <String>[],
        'isKeyword': ['void'],
        'void': ['void'],
        'var': const <String>[],
        'Foo': const <String>[],
      });
    });

    test('drops a token outside the legend or the file', () {
      check(
        decodedTexts([
          0, 0, 4, 99, 0, // unknown type; the cursor still advances past it
          ...data.take(5),
          5, 0, 1, type('keyword'), 0, // line 5 does not exist
        ], lines),
      ).deepEquals(['/// Doc for [']);
    });

    test('cuts the line break off the token of a multi-line string', () {
      check(
        decodedTexts(
          [
            0, 0, 5, type('string'), 0, // `'''a` and the line break
            1, 0, 1, type('string'), 0, // an empty line
            1, 0, 3, type('string'), 0,
          ],
          ["'''a", '', "'''"],
        ),
      ).deepEquals(["'''a", "'''"]);
    });

    test('drops a token on the line after the last line of the file', () {
      check(
        decodedTexts([
          ...data.take(5),
          lines.length,
          0,
          0,
          type('keyword'),
          0,
        ], lines),
      ).deepEquals(['/// Doc for [']);
    });

    test('drops the punctuation in an interpolation, but not a name', () {
      check(
        decodedTexts(
          [
            0, 0, 1, type('string'), 0, // '
            0, 1, 2, type('source'), mods(['interpolation']), // ${
            0, 2, 1, type('parameter'), 0, // d
            0, 1, 1, type('source'), mods(['interpolation']), // .
            0, 1, 3, type('source'), 0, // foo
            0, 3, 3, type('source'), mods(['interpolation']), // ()}
            0, 3, 1, type('string'), 0, // '
          ],
          [r"'${d.foo()}'"],
        ),
      ).deepEquals(["'", 'd', 'foo', "'"]);
    });

    test('ignores the numbers after the last whole token', () {
      check(
        decodedTexts([...data.take(5), 0, 13, 3, type('class')], lines),
      ).deepEquals(['/// Doc for [']);
    });

    test(
      'a comment without the `documentation` modifier is not a doc comment',
      () {
        final decoded = decodeSemanticTokens(
          [0, 0, 3, type('comment'), 0],
          legend,
          lines,
        );
        check(decoded.single.isDocComment).isFalse;
      },
    );

    test("lookups find a line's first token and a token by start", () {
      check((
        tokens.firstOnLine(0)?.text,
        tokens.firstOnLine(1)?.text,
        tokens.firstOnLine(7)?.text,
      )).equals(('/// Doc for [', '@', null));
      check((
        tokens.startingAt(const .new(line: 0, character: 13))?.text,
        tokens.startingAt(const .new(line: 0, character: 14))?.text,
      )).equals(('Foo', null));
      check(
        tokens
            .between(
              const .new(line: 0, character: 0),
              const .new(line: 2, character: 0),
            )
            .map((t) => t.text),
      ).deepEquals(['/// Doc for [', 'Foo', '].', '@', 'override']);
    });
  });

  group('SourceIndex with cached tokens', () {
    final path = p.absolute('a.dart');
    final sources = SourceIndex()
      ..cacheContent(path, lines.join('\n'))
      ..cacheSemanticTokens(path, decodeSemanticTokens(data, legend, lines));

    Location at(String path, int line, int character) => .new(
      uri: File(path).uri.toString(),
      range: .new(
        start: .new(line: line, character: character),
        end: .new(line: line, character: character + 1),
      ),
    );

    test('a reference on a doc-comment line is a doc reference', () {
      check((
        sources.isDocReference(at(path, 0, 13)),
        sources.isDocReference(at(path, 2, 5)),
      )).equals((true, false));
    });

    test('a file without tokens yields no doc references', () {
      final other = p.absolute('b.dart');
      sources.cacheContent(other, '/// [Foo]\n');
      check(sources.isDocReference(at(other, 0, 5))).isFalse;
    });

    /// The outline of `f`, whose name has a range only with [withName].
    Outline outline({bool withName = true}) => .fromJson({
      'element': {
        'kind': 'FUNCTION',
        'name': 'f',
        if (withName)
          'range': {
            'start': {'line': 2, 'character': 5},
            'end': {'line': 2, 'character': 6},
          },
      },
      'range': {
        'start': {'line': 0, 'character': 0},
        'end': {'line': 2, 'character': 11},
      },
      'codeRange': {
        'start': {'line': 2, 'character': 0},
        'end': {'line': 2, 'character': 11},
      },
    });

    test('leading metadata is the tokens before the code', () {
      check(
        sources.leadingMetadata(path, outline()).map((t) => t.text),
      ).deepEquals(['/// Doc for [', 'Foo', '].', '@', 'override']);
    });

    test('the tokens before the name run from the code to the name', () {
      check(
        sources.tokensBeforeName(path, outline()).map((t) => t.text),
      ).deepEquals(['void']);
      check(sources.tokensBeforeName(path, outline(withName: false))).isEmpty;
    });
  });

  SemanticToken token(String type, String text) => .new(
    line: 0,
    character: 0,
    length: text.length,
    type: type,
    modifiers: const {},
    text: text,
  );

  test(
    '`stringValue` is the text of a string literal without escapes or interpolations',
    () {
      const expected = {
        "'vm:entry-point'": 'vm:entry-point',
        '"vm:entry-point"': 'vm:entry-point',
        "r'vm:entry-point'": 'vm:entry-point',
        "'''vm:entry-point'''": 'vm:entry-point',
        '"""vm:entry-point"""': 'vm:entry-point',
        r"'vm:entry\-point'": null,
        r"'vm:$point'": null,
        '\'vm:entry-point"': null,
      };

      check({
        for (final text in expected.keys)
          text: token('string', text).stringValue,
      }).deepEquals(expected);
      check(token('variable', 'entryPoint').stringValue).isNull;
    },
  );

  group('SemanticTokenLookup.annotationArgumentAfter', () {
    // The tokens that the server gives annotations: their punctuation has
    // the type `annotation`.
    final at = token('annotation', '@');
    final open = token('annotation', '(');
    final close = token('annotation', ')');
    SemanticToken string(String text) => token('string', text);
    SemanticToken name(String text) => token('class', text);

    test('is the first argument, from the `@` or from the name', () {
      final tokens = [
        at,
        name('pragma'),
        open,
        string("'vm:entry-point'"),
        close,
      ];

      check((
        tokens.annotationArgumentAfter(0),
        tokens.annotationArgumentAfter(1),
      )).equals(('vm:entry-point', 'vm:entry-point'));
    });

    test('skips an import prefix, type arguments and a named constructor', () {
      final prefixed = [
        at,
        token('variable', 'core'),
        token('annotation', '.'),
        name('pragma'),
        open,
        string("'a'"),
        close,
      ];
      final typed = [
        at,
        name('Story'),
        token('annotation', '<'),
        name('int'),
        token('annotation', '>('),
        string("'b'"),
        close,
      ];
      final named = [
        at,
        name('Story'),
        token('annotation', '<'),
        name('int'),
        token('annotation', '>.'),
        token('method', 'dark'),
        open,
        string("'c'"),
        close,
      ];

      check([
        prefixed.annotationArgumentAfter(0),
        typed.annotationArgumentAfter(0),
        named.annotationArgumentAfter(0),
      ]).deepEquals(['a', 'b', 'c']);
    });

    test(
      'is `null` without arguments and for a first argument that is no plain string',
      () {
        final cases = [
          // `@story @Story('a')`: the argument of the next annotation is
          // not the constant's.
          [
            at,
            token('property', 'story'),
            at,
            name('Story'),
            open,
            string("'a'"),
            close,
          ],
          // `@Story()`
          [at, name('Story'), open, close],
          // `@Story(b: 'a')`
          [
            at,
            name('Story'),
            open,
            token('parameter', 'b'),
            string("'a'"),
            close,
          ],
        ];

        check(
          cases.map((tokens) => tokens.annotationArgumentAfter(0)),
        ).every(.it()..isNull);
      },
    );
  });
}
