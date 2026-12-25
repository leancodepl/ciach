import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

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
      check(tokens.map((t) => t.text).toList()).deepEquals([
        '/// Doc for [',
        'Foo',
        '].',
        '@',
        'override',
        'void',
        'f',
      ]);
      check(tokens[1])
        ..has(
          'start',
          (s) => s.start,
        ).equals(const .new(line: 0, character: 13))
        ..has('type', (s) => s.type).equals('class')
        ..has('isKeywordNamed Foo', (s) => s.isKeywordNamed('Foo')).isFalse;
      check(tokens[0].isDocComment).isTrue;
      check(tokens[2].isDocComment).isTrue;
      check(tokens[4].isAnnotationNamed('override')).isTrue;
      check(tokens[4].isAnnotationNamed('Override')).isFalse;
      check(tokens[5])
        ..has('isKeyword', (s) => s.isKeyword).isTrue
        ..has('isKeywordNamed void', (s) => s.isKeywordNamed('void')).isTrue
        ..has('isKeywordNamed var', (s) => s.isKeywordNamed('var')).isFalse
        ..has('modifiers', (s) => s.modifiers).deepEquals({'void'});
      check(tokens[6].modifiers).deepEquals({'declaration'});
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
      check(decoded.map((t) => t.text)).deepEquals(['/// Doc for [']);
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
      check(decoded.map((t) => t.text)).deepEquals(["'''a", "'''"]);
    });

    test('drops a token on the line after the last line of the file', () {
      final decoded = decodeSemanticTokens(
        [...data.take(5), lines.length, 0, 0, type('keyword'), 0],
        legend,
        lines,
      );
      check(decoded.map((t) => t.text)).deepEquals(['/// Doc for [']);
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
      check(decoded.map((t) => t.text)).deepEquals(["'", 'd', 'foo', "'"]);
    });

    test('ignores the numbers after the last whole token', () {
      final decoded = decodeSemanticTokens(
        [...data.take(5), 0, 13, 3, type('class')],
        legend,
        lines,
      );
      check(decoded.map((t) => t.text)).deepEquals(['/// Doc for [']);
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

    test('`lastIn` is the last token that starts within the range', () {
      check(
        tokens
            .lastIn(
              const .new(
                start: .new(line: 0, character: 0),
                end: .new(line: 0, character: 1),
              ),
            )
            ?.text,
      ).equals('/// Doc for [');
      check(
        tokens
            .lastIn(
              const .new(
                start: .new(line: 1, character: 0),
                end: .new(line: 1, character: 9),
              ),
            )
            ?.text,
      ).equals('override');
    });

    test('`lastIn` is `null` for a range that no token starts in', () {
      check(
        tokens.lastIn(
          const .new(
            start: .new(line: 0, character: 1),
            end: .new(line: 0, character: 12),
          ),
        ),
      ).isNull;
      check(
        tokens.lastIn(
          const .new(
            start: .new(line: 0, character: 0),
            end: .new(line: 0, character: 0),
          ),
        ),
      ).isNull;
    });

    test("lookups find a line's first token and a token by start", () {
      check(tokens.firstOnLine(0)?.text).equals('/// Doc for [');
      check(tokens.firstOnLine(1)?.text).equals('@');
      check(tokens.firstOnLine(7)).isNull;
      check(
        tokens.startingAt(const .new(line: 0, character: 13))?.text,
      ).equals('Foo');
      check(tokens.startingAt(const .new(line: 0, character: 14))).isNull;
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
    late Directory tempDir;
    late String path;
    late SourceIndex sources;

    setUp(() {
      tempDir = createTempDir();
      path = p.join(tempDir.path, 'a.dart');
      File(path).writeAsStringSync(source);
      sources = .new()
        ..cacheLines(path, lines)
        ..cacheSemanticTokens(path, decodeSemanticTokens(data, legend, lines));
    });

    Location at(int line, int character) => .new(
      uri: File(path).uri.toString(),
      range: .new(
        start: .new(line: line, character: character),
        end: .new(line: line, character: character + 1),
      ),
    );

    test('a reference on a doc-comment line is a doc reference', () {
      check(sources.isDocReference(at(0, 13))).isTrue;
      check(sources.isDocReference(at(2, 5))).isFalse;
    });

    test('a file without tokens yields no doc references', () {
      final other = p.join(tempDir.path, 'b.dart');
      File(other).writeAsStringSync('/// [Foo]\n');
      check(
        sources.isDocReference(
          .new(
            uri: File(other).uri.toString(),
            range: const .new(
              start: .new(line: 0, character: 5),
              end: .new(line: 0, character: 8),
            ),
          ),
        ),
      ).isFalse;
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
      check(
        sources.leadingMetadata(path, outline).map((t) => t.text),
      ).deepEquals(['/// Doc for [', 'Foo', '].', '@', 'override']);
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
      check(
        sources
            .tokensBeforeName(path, outline(withName: true))
            .map((t) => t.text),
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

  group('SemanticToken.stringValue', () {
    test('is the text between the quotes of a plain string literal', () {
      check(
        [
          "'vm:entry-point'",
          '"vm:entry-point"',
          "r'vm:entry-point'",
          "'''vm:entry-point'''",
          '"""vm:entry-point"""',
        ].map((text) => token('string', text).stringValue),
      ).every(.it()..equals('vm:entry-point'));
    });

    test(
      'is `null` for a string with an escape or an interpolation, and for another token',
      () {
        check(
          [
            token('string', r"'vm:entry\-point'"),
            token('string', r"'vm:$point'"),
            token('string', '\'vm:entry-point"'),
            token('variable', 'entryPoint'),
          ].map((token) => token.stringValue),
        ).every(.it()..isNull);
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
