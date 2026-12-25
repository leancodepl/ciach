import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/declarations.dart';

void main() {
  group('EntryPoint.fromConfig', () {
    /// Checks which declarations [rule] matches, by their file, name, kind and
    /// container.
    void expectMatches(
      EntryPoint rule,
      Map<(String, String, SymbolKind, String?), bool> expected,
    ) => check({
      for (final (path, name, kind, container) in expected.keys)
        (path, name, kind, container): rule.matches(
          declarationAt(path, symbol(name, kind: kind), container),
        ),
    }).deepEquals(expected);

    test('a bare name matches in any file, whatever the kind', () {
      final rule = EntryPoint.fromConfig('bootstrap');

      check(rule.files).isEmpty;
      expectMatches(rule, const {
        ('lib/a.dart', 'bootstrap', .function, null): true,
        ('bin/b.dart', 'bootstrap', .function, null): true,
        ('lib/a.dart', 'bootstrap', .variable, null): true,
        ('lib/a.dart', 'bootstrapped', .function, null): false,
      });
    });

    test('globs narrow the file, any of them matching', () {
      expectMatches(
        .fromConfig('registerWith', files: ['lib/**_plugin.dart', 'bin/**']),
        const {
          ('lib/src/my_plugin.dart', 'registerWith', .function, null): true,
          ('bin/tool.dart', 'registerWith', .function, null): true,
          ('lib/src/my_helper.dart', 'registerWith', .function, null): false,
        },
      );
    });

    test('a qualified name matches a member of that container only', () {
      expectMatches(.fromConfig('MyPlugin.registerWith'), const {
        ('lib/a.dart', 'registerWith', .method, 'MyPlugin'): true,
        ('lib/a.dart', 'registerWith', .method, 'Other'): false,
        ('lib/a.dart', 'registerWith', .function, null): false,
      });
    });

    test('a constructor rule uses the name the report prints', () {
      expectMatches(.fromConfig('Parked.new'), const {
        ('a.dart', 'Parked', .constructor, 'Parked'): true,
        ('a.dart', 'Parked.make', .constructor, 'Parked'): false,
      });
      expectMatches(.fromConfig('Parked.make'), const {
        ('a.dart', 'Parked.make', .constructor, 'Parked'): true,
      });
    });

    test('a type name matches its unnamed constructor, except in an enum', () {
      final rule = EntryPoint.fromConfig('Card');

      expectMatches(rule, const {
        ('lib/a.dart', 'Card', .constructor, 'Card'): true,
        ('lib/a.dart', 'Card.blank', .constructor, 'Card'): false,
        ('lib/a.dart', 'Card', .method, 'Card'): false,
      });
      check(
        rule.matches(
          declarationAt(
            'lib/a.dart',
            symbol('Card', kind: .constructor),
            'Card',
            inEnum: true,
          ),
        ),
      ).isFalse;
    });

    test('Class.Class is rejected with a hint to write Class.new', () {
      check(
        () => EntryPoint.fromConfig('Parked.Parked'),
      ).throws<FormatException>().message.contains('`Parked.new`');
    });

    test('a bare name never matches a member', () {
      expectMatches(.fromConfig('registerWith'), const {
        ('lib/a.dart', 'registerWith', .method, 'P'): false,
      });
    });

    test('prints as the name and its files', () {
      check('${EntryPoint.fromConfig('bootstrap')}').equals('bootstrap');
      check(
        '${EntryPoint.fromConfig('run', files: ['a/**', 'b/**'])}',
      ).equals('run in a/** or b/**');
    });

    test('rejects type parameters in a name, with a hint', () {
      check(() => EntryPoint.fromConfig('Box<T>.convert'))
          .throws<FormatException>()
          .message
          .contains('type parameters are not part');
    });

    test('rejects a name that is not an identifier', () {
      for (final name in ['', 'a-b', '1abc', 'a.b.c', 'a b', 'A.']) {
        check(
          () => EntryPoint.fromConfig(name),
          because: "for '$name'",
        ).throws<FormatException>().message.contains('not a declaration name');
      }
    });

    test('rejects an invalid glob with the glob as the error source', () {
      check(() => EntryPoint.fromConfig('x', files: ['lib/[']))
          .throws<FormatException>()
          .has('source', (e) => e.source)
          .equals('lib/[');
    });
  });

  group('built-in conventions', () {
    final rules = EntryPoints(const []);

    /// A class annotated with `@[annotation]`, which [package] declares, or
    /// an unknown package when it is `null`.
    ResolvedDeclaration annotatedClass(String annotation, String? package) =>
        .new(
          relativePath: 'lib/a.dart',
          symbol: symbol('Counter', kind: .class$),
          annotationPackages: {const .new(line: 0, character: 1): ?package},
          leadingMetadata: [
            SemanticToken(
              line: 0,
              character: 1,
              length: annotation.length,
              type: 'class',
              modifiers: const {'annotation'},
              text: annotation,
            ),
          ],
        );

    /// What the rules keep of [type]: the reason why they keep the type, if
    /// they do, and the members that they select.
    List<Object> kept(ResolvedDeclaration type) => [
      ?rules.match(type)?.reason,
      for (final members in rules.keptMembersOf(type)) members.selection,
    ];

    test(
      '`@JSExport` keeps the class and its public members, and `@reflectiveTest` keeps the test methods, when a package that the rule names declares it',
      () {
        const exported = [
          'exported to JavaScript by `@JSExport`',
          MemberSelection.publicMembers,
        ];
        const expected = {
          ('JSExport', 'dart:js_interop'): exported,
          ('JSExport', 'dart:_js_annotations'): exported,
          ('JSExport', 'js'): exported,
          ('JSExport', 'app'): <Object>[],
          ('JSExport', null): <Object>[],
          ('reflectiveTest', 'test_reflective_loader'): [
            MemberSelection.reflectiveTestMethods,
          ],
          ('reflectiveTest', 'app'): <Object>[],
        };
        check({
          for (final (annotation, package) in expected.keys)
            (annotation, package): kept(annotatedClass(annotation, package)),
        }).deepEquals(expected);
      },
    );

    test('an FFI struct keeps its fields but may be removed as a whole', () {
      check(
        kept(
          .new(
            relativePath: 'lib/a.dart',
            symbol: symbol('Point', kind: .class$),
            isStruct: true,
          ),
        ),
      ).deepEquals([MemberSelection.structFields]);
    });

    test(
      'the built-in rules name `JSExport`, `pragma` and `reflectiveTest`',
      () {
        check(
          rules.annotationNamesIn('lib/a.dart'),
        ).deepEquals({'JSExport', 'pragma', 'reflectiveTest'});
      },
    );

    /// A token of [type] with [text], such as `(` or `'vm:entry-point'`.
    SemanticToken token(
      String type,
      String text, {
      Set<String> modifiers = const {},
    }) => .new(
      line: 0,
      character: 0,
      length: text.length,
      type: type,
      modifiers: modifiers,
      text: text,
    );

    /// The tokens of `@[name]([arguments])`, with [prefix] before [name].
    List<SemanticToken> annotation(
      String name,
      List<String> arguments, {
      String? prefix,
    }) => [
      token('annotation', '@'),
      if (prefix != null) ...[
        token('variable', prefix, modifiers: const {'importPrefix'}),
        token('annotation', '.'),
      ],
      token('class', name, modifiers: const {'annotation'}),
      token('annotation', '('),
      for (final argument in arguments) token('string', argument),
      token('annotation', ')'),
    ];

    /// The reason to keep a function whose annotation has the tokens
    /// [leadingMetadata] and is declared in [package].
    String? reasonFor(
      List<SemanticToken> leadingMetadata, {
      String package = 'dart:core',
    }) => rules
        .match(
          .new(
            relativePath: 'lib/a.dart',
            symbol: symbol('callback'),
            leadingMetadata: leadingMetadata,
            annotationPackages: {const .new(line: 0, character: 0): package},
          ),
        )
        ?.reason;

    test(
      "only `@pragma` with `'vm:entry-point'` as its first argument keeps the declaration, with an import prefix, any quotes or a second argument",
      () {
        const reason =
            "marked `@pragma('vm:entry-point')` for native code or reflection";
        check({
          for (final tokens in [
            annotation('pragma', ["'vm:entry-point'"]),
            annotation('pragma', ['"vm:entry-point"'], prefix: 'core'),
            annotation('pragma', ["r'vm:entry-point'", "'call'"]),
            annotation('pragma', ["'vm:prefer-inline'"]),
            annotation('pragma', ["'dart2js:noInline'", "'vm:entry-point'"]),
            annotation('Deprecated', ["'vm:entry-point'"]),
          ])
            tokens.map((token) => token.text).join(): reasonFor(tokens),
        }).deepEquals({
          "@pragma('vm:entry-point')": reason,
          '@core.pragma("vm:entry-point")': reason,
          "@pragma(r'vm:entry-point''call')": reason,
          "@pragma('vm:prefer-inline')": null,
          "@pragma('dart2js:noInline''vm:entry-point')": null,
          "@Deprecated('vm:entry-point')": null,
        });
      },
    );

    test('a `pragma` from another package keeps nothing', () {
      check(
        reasonFor(annotation('pragma', ["'vm:entry-point'"]), package: 'app'),
      ).isNull;
    });

    test(
      '`main` in any file and `testExecutable` in a `flutter_test_config.dart` are entry points, but not as members',
      () {
        const main = (label: 'main', reason: 'the program entry point');
        const testExecutable = (
          label: 'testExecutable',
          reason: 'called by the `flutter test` bootstrap',
        );
        const config = 'flutter_test_config.dart';
        const expected =
            <
              (String, String, SymbolKind, String?),
              ({String label, String reason})?
            >{
              ('bin/app.dart', 'main', .function, null): main,
              ('test/a_test.dart', 'main', .function, null): main,
              ('lib/a.dart', 'main', .method, 'Runner'): null,
              (config, 'testExecutable', .function, null): testExecutable,
              ('test/$config', 'testExecutable', .function, null):
                  testExecutable,
              ('test/a/$config', 'testExecutable', .function, null):
                  testExecutable,
              // The bootstrap calls it, whatever its shape.
              ('test/$config', 'testExecutable', .variable, null):
                  testExecutable,
              ('test/$config', 'testExecutable', .method, 'Config'): null,
              ('test/my_$config', 'testExecutable', .function, null): null,
              ('test/test_config.dart', 'testExecutable', .function, null):
                  null,
            };
        check({
          for (final (path, name, kind, container) in expected.keys)
            (path, name, kind, container): rules
                .match(declarationAt(path, symbol(name, kind: kind), container))
                ?.let((rule) => (label: rule.label, reason: rule.reason)),
        }).deepEquals(expected);
      },
    );
  });

  test('a project rule is consulted after the built-in ones', () {
    final rules = EntryPoints([
      .fromConfig('main', files: ['tool/**']),
    ]);

    check(
      rules.match(declarationAt('tool/gen.dart', symbol('main'), null))?.reason,
    ).equals('the program entry point');
    check(
      rules.match(declarationAt('lib/a.dart', symbol('serve'), null)),
    ).isNull;
    check(
      EntryPoints([
        .fromConfig('serve'),
      ]).match(declarationAt('lib/a.dart', symbol('serve'), null))?.reason,
    ).isNotNull().contains('entry-points');
  });

  group('EntryPoint.publicMethodsOfSubtypes', () {
    final rule = EntryPoint.publicMethodsOfSubtypes(
      'Endpoint',
      package: 'serverpod',
      reason: 'called by the Serverpod dispatcher',
    );
    final rules = EntryPoints([rule]);
    final endpoint = ResolvedDeclaration(
      relativePath: 'lib/greeting.dart',
      symbol: symbol('GreetingEndpoint', kind: .class$),
      supertypes: {
        const .new('Endpoint', 'serverpod'),
        const .new('Object', null),
      },
    );

    test('keeps a class with the supertype from that package', () {
      check(rules.match(endpoint)).equals(rule);
      check(
        rules.match(
          .new(
            relativePath: 'lib/greeting.dart',
            symbol: symbol('LocalEndpoint', kind: .class$),
            supertypes: {const .new('Endpoint', 'app')},
          ),
        ),
      ).isNull;
    });

    test('keeps the public methods of such a class', () {
      check(rules.keptMembersOf(endpoint).single)
        ..identicalTo(rule.members!)
        ..has(
          'selected',
          (members) => [
            member('hello', .method),
            member('_helper', .method),
            member('name', .field),
          ].where(members.selection.includes).map((m) => m.symbol.name),
        ).deepEquals(['hello']);
    });
  });
}
