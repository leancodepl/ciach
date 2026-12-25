import 'dart:io';

import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;
import 'package:test/test.dart';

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

    test('resolves positions, types, modifiers and text', () {
      expect(tokens.map((t) => t.text).toList(), [
        '/// Doc for [',
        'Foo',
        '].',
        '@',
        'override',
        'void',
        'f',
      ]);
      expect(tokens[1].start, const Position(line: 0, character: 13));
      expect(tokens[1].type, 'class');
      expect(tokens[0].isDocComment, isTrue);
      expect(tokens[2].isDocComment, isTrue);
      expect(tokens[4].isAnnotationNamed('override'), isTrue);
      expect(tokens[4].isAnnotationNamed('Override'), isFalse);
      expect(tokens[5].isKeyword, isTrue);
      expect(tokens[5].isKeywordNamed('void'), isTrue);
      expect(tokens[5].isKeywordNamed('var'), isFalse);
      expect(tokens[1].isKeywordNamed('Foo'), isFalse);
      expect(tokens[5].modifiers, {'void'});
      expect(tokens[6].modifiers, {'declaration'});
    });

    test('drops a token outside the legend or the file', () {
      final decoded = decodeSemanticTokens(
        [
          0, 0, 4, 99, 0, // unknown type; the cursor still advances past it
          ...data.take(5),
          5, 0, 1, type('keyword'), 0, // line 5 does not exist
        ],
        legend,
        lines,
      );
      expect(decoded.map((t) => t.text), ['/// Doc for [']);
    });

    test('cuts the line break off the token of a multi-line string', () {
      final decoded = decodeSemanticTokens(
        [
          0, 0, 5, type('string'), 0, // `'''a` and the line break
          1, 0, 1, type('string'), 0, // an empty line
          1, 0, 3, type('string'), 0,
        ],
        legend,
        ["'''a", '', "'''"],
      );
      expect(decoded.map((t) => t.text), ["'''a", "'''"]);
    });

    test('drops a token on the line after the last line of the file', () {
      final decoded = decodeSemanticTokens(
        [...data.take(5), lines.length, 0, 0, type('keyword'), 0],
        legend,
        lines,
      );
      expect(decoded.map((t) => t.text), ['/// Doc for [']);
    });

    test('drops the punctuation in an interpolation, but not a name', () {
      final decoded = decodeSemanticTokens(
        [
          0, 0, 1, type('string'), 0, // '
          0, 1, 2, type('source'), mods(['interpolation']), // ${
          0, 2, 1, type('parameter'), 0, // d
          0, 1, 1, type('source'), mods(['interpolation']), // .
          0, 1, 3, type('source'), 0, // foo
          0, 3, 3, type('source'), mods(['interpolation']), // ()}
          0, 3, 1, type('string'), 0, // '
        ],
        legend,
        [r"'${d.foo()}'"],
      );
      expect(decoded.map((t) => t.text), ["'", 'd', 'foo', "'"]);
    });

    test('ignores the numbers after the last whole token', () {
      final decoded = decodeSemanticTokens(
        [...data.take(5), 0, 13, 3, type('class')],
        legend,
        lines,
      );
      expect(decoded.map((t) => t.text), ['/// Doc for [']);
    });

    test(
      'a comment without the `documentation` modifier is not a doc comment',
      () {
        final decoded = decodeSemanticTokens(
          [0, 0, 3, type('comment'), 0],
          legend,
          lines,
        );
        expect(decoded.single.isDocComment, isFalse);
      },
    );

    test('`lastIn` is the last token that starts within the range', () {
      expect(
        tokens
            .lastIn(
              const .new(
                start: .new(line: 0, character: 0),
                end: .new(line: 0, character: 1),
              ),
            )
            ?.text,
        '/// Doc for [',
      );
      expect(
        tokens
            .lastIn(
              const .new(
                start: .new(line: 1, character: 0),
                end: .new(line: 1, character: 9),
              ),
            )
            ?.text,
        'override',
      );
    });

    test('`lastIn` is `null` for a range that no token starts in', () {
      expect(
        tokens.lastIn(
          const .new(
            start: .new(line: 0, character: 1),
            end: .new(line: 0, character: 12),
          ),
        ),
        isNull,
      );
      expect(
        tokens.lastIn(
          const .new(
            start: .new(line: 0, character: 0),
            end: .new(line: 0, character: 0),
          ),
        ),
        isNull,
      );
    });

    test("lookups find a line's first token and a token by start", () {
      expect(tokens.firstOnLine(0)?.text, '/// Doc for [');
      expect(tokens.firstOnLine(1)?.text, '@');
      expect(tokens.firstOnLine(7), isNull);
      expect(
        tokens.startingAt(const .new(line: 0, character: 13))?.text,
        'Foo',
      );
      expect(tokens.startingAt(const .new(line: 0, character: 14)), isNull);
      expect(
        tokens
            .between(
              const .new(line: 0, character: 0),
              const .new(line: 2, character: 0),
            )
            .map((t) => t.text),
        ['/// Doc for [', 'Foo', '].', '@', 'override'],
      );
    });
  });

  group('SourceIndex with cached tokens', () {
    late Directory tempDir;
    late String path;
    late SourceIndex sources;

    setUp(() {
      tempDir = .systemTemp.createTempSync('ciach_tokens_test_');
      path = p.join(tempDir.path, 'a.dart');
      File(path).writeAsStringSync(source);
      sources = .new()
        ..cacheLines(path, lines)
        ..cacheSemanticTokens(path, decodeSemanticTokens(data, legend, lines));
    });

    tearDown(() {
      tempDir.deleteSync(recursive: true);
    });

    Location at(int line, int character) => .new(
      uri: File(path).uri.toString(),
      range: .new(
        start: .new(line: line, character: character),
        end: .new(line: line, character: character + 1),
      ),
    );

    test('a reference on a doc-comment line is a doc reference', () {
      expect(sources.isDocReference(at(0, 13)), isTrue);
      expect(sources.isDocReference(at(2, 5)), isFalse);
    });

    test('a file without tokens yields no doc references', () {
      final other = p.join(tempDir.path, 'b.dart');
      File(other).writeAsStringSync('/// [Foo]\n');
      expect(
        sources.isDocReference(
          .new(
            uri: File(other).uri.toString(),
            range: const .new(
              start: .new(line: 0, character: 5),
              end: .new(line: 0, character: 8),
            ),
          ),
        ),
        isFalse,
      );
    });

    test('leading metadata is the tokens before the code', () {
      final outline = Outline.fromJson({
        'element': {'kind': 'FUNCTION', 'name': 'f'},
        'range': {
          'start': {'line': 0, 'character': 0},
          'end': {'line': 2, 'character': 11},
        },
        'codeRange': {
          'start': {'line': 2, 'character': 0},
          'end': {'line': 2, 'character': 11},
        },
      });
      expect(sources.leadingMetadata(path, outline).map((t) => t.text), [
        '/// Doc for [',
        'Foo',
        '].',
        '@',
        'override',
      ]);
    });

    test('the tokens before the name run from the code to the name', () {
      Outline outline({required bool withName}) => .fromJson({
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
      expect(
        sources
            .tokensBeforeName(path, outline(withName: true))
            .map((t) => t.text),
        ['void'],
      );
      expect(sources.tokensBeforeName(path, outline(withName: false)), isEmpty);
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

  group('SemanticToken.stringValue', () {
    test('is the text between the quotes of a plain string literal', () {
      expect(
        [
          "'vm:entry-point'",
          '"vm:entry-point"',
          "r'vm:entry-point'",
          "'''vm:entry-point'''",
          '"""vm:entry-point"""',
        ].map((text) => token('string', text).stringValue),
        everyElement('vm:entry-point'),
      );
    });

    test(
      'is `null` for a string with an escape or an interpolation, and for another token',
      () {
        expect(
          [
            token('string', r"'vm:entry\-point'"),
            token('string', r"'vm:$point'"),
            token('string', '\'vm:entry-point"'),
            token('variable', 'entryPoint'),
          ].map((token) => token.stringValue),
          everyElement(isNull),
        );
      },
    );
  });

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

      expect(
        (tokens.annotationArgumentAfter(0), tokens.annotationArgumentAfter(1)),
        ('vm:entry-point', 'vm:entry-point'),
      );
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

      expect(
        [
          prefixed.annotationArgumentAfter(0),
          typed.annotationArgumentAfter(0),
          named.annotationArgumentAfter(0),
        ],
        ['a', 'b', 'c'],
      );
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

        expect(
          cases.map((tokens) => tokens.annotationArgumentAfter(0)),
          everyElement(isNull),
        );
      },
    );
  });
}
