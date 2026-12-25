import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/declarations.dart';

void main() {
  group('EntryPoint.fromConfig', () {
    test('a bare name matches in any file, whatever the kind', () {
      final rule = EntryPoint.fromConfig('bootstrap');

      check(rule.files).isEmpty;
      check(
        rule.matches(declarationAt('lib/a.dart', symbol('bootstrap'), null)),
      ).isTrue;
      check(
        rule.matches(declarationAt('bin/b.dart', symbol('bootstrap'), null)),
      ).isTrue;
      check(
        rule.matches(
          declarationAt(
            'lib/a.dart',
            symbol('bootstrap', kind: .variable),
            null,
          ),
        ),
      ).isTrue;
      check(
        rule.matches(declarationAt('lib/a.dart', symbol('bootstrapped'), null)),
      ).isFalse;
    });

    test('globs narrow the file, any of them matching', () {
      final rule = EntryPoint.fromConfig(
        'registerWith',
        files: ['lib/**_plugin.dart', 'bin/**'],
      );

      check(
        rule.matches(
          declarationAt('lib/src/my_plugin.dart', symbol('registerWith'), null),
        ),
      ).isTrue;
      check(
        rule.matches(
          declarationAt('bin/tool.dart', symbol('registerWith'), null),
        ),
      ).isTrue;
      check(
        rule.matches(
          declarationAt('lib/src/my_helper.dart', symbol('registerWith'), null),
        ),
      ).isFalse;
    });

    test('a qualified name matches a member of that container only', () {
      final rule = EntryPoint.fromConfig('MyPlugin.registerWith');
      final member = symbol('registerWith', kind: .method);

      check(
        rule.matches(declarationAt('lib/a.dart', member, 'MyPlugin')),
      ).isTrue;
      check(rule.matches(declarationAt('lib/a.dart', member, 'Other'))).isFalse;
      check(
        rule.matches(declarationAt('lib/a.dart', symbol('registerWith'), null)),
      ).isFalse;
    });

    test('a constructor rule uses the name the report prints', () {
      final unnamed = symbol('Parked', kind: .constructor);
      final named = symbol('Parked.make', kind: .constructor);

      check(
        EntryPoint.fromConfig(
          'Parked.new',
        ).matches(declarationAt('a.dart', unnamed, 'Parked')),
      ).isTrue;
      check(
        EntryPoint.fromConfig(
          'Parked.make',
        ).matches(declarationAt('a.dart', named, 'Parked')),
      ).isTrue;
      check(
        EntryPoint.fromConfig(
          'Parked.new',
        ).matches(declarationAt('a.dart', named, 'Parked')),
      ).isFalse;
    });

    test('a type name matches its unnamed constructor, except in an enum', () {
      final rule = EntryPoint.fromConfig('Card');
      final unnamed = symbol('Card', kind: .constructor);
      final named = symbol('Card.blank', kind: .constructor);

      check(rule.matches(declarationAt('lib/a.dart', unnamed, 'Card'))).isTrue;
      check(
        rule.matches(
          declarationAt('lib/a.dart', unnamed, 'Card', inEnum: true),
        ),
      ).isFalse;
      check(rule.matches(declarationAt('lib/a.dart', named, 'Card'))).isFalse;
      check(
        rule.matches(
          declarationAt('lib/a.dart', symbol('Card', kind: .method), 'Card'),
        ),
      ).isFalse;
    });

    test('Class.Class is rejected with a hint to write Class.new', () {
      check(
        () => EntryPoint.fromConfig('Parked.Parked'),
      ).throws<FormatException>().message.contains('`Parked.new`');
    });

    test('a bare name never matches a member', () {
      final rule = EntryPoint.fromConfig('registerWith');

      check(
        rule.matches(
          declarationAt(
            'lib/a.dart',
            symbol('registerWith', kind: .method),
            'P',
          ),
        ),
      ).isFalse;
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

    /// A class annotated with `@[annotation]`, which [package] declares.
    ResolvedDeclaration annotatedClass(
      String annotation, {
      required String package,
    }) => .new(
      relativePath: 'lib/a.dart',
      symbol: symbol('Counter', kind: .class$),
      annotationPackages: {const .new(line: 0, character: 1): package},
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

    test('`@JSExport` keeps the class and its public members', () {
      final counter = annotatedClass('JSExport', package: 'dart:js_interop');

      check(rules.match(counter)?.reason).isNotNull().contains('`@JSExport`');
      check(
        rules.keptMembersOf(counter).map((members) => members.selection),
      ).deepEquals([MemberSelection.publicMembers]);
    });

    test(
      '`@JSExport` from `dart:_js_annotations` or `package:js` keeps the class',
      () {
        for (final package in ['dart:_js_annotations', 'js']) {
          check(
            rules.match(annotatedClass('JSExport', package: package)),
            because: 'for $package',
          ).isNotNull();
        }
      },
    );

    test('a `JSExport` from another package keeps nothing', () {
      final counter = annotatedClass('JSExport', package: 'app');

      check(rules.match(counter)).isNull;
      check(rules.keptMembersOf(counter)).isEmpty;
    });

    test('`@reflectiveTest` keeps the test methods but not the class', () {
      final test = annotatedClass(
        'reflectiveTest',
        package: 'test_reflective_loader',
      );

      check(rules.match(test)).isNull;
      check(
        rules.keptMembersOf(test).map((members) => members.selection),
      ).deepEquals([MemberSelection.reflectiveTestMethods]);
    });

    test('a `reflectiveTest` from another package keeps no methods', () {
      check(
        rules.keptMembersOf(annotatedClass('reflectiveTest', package: 'app')),
      ).isEmpty;
    });

    test('an FFI struct keeps its fields but may be removed as a whole', () {
      final struct = ResolvedDeclaration(
        relativePath: 'lib/a.dart',
        symbol: symbol('Point', kind: .class$),
        isStruct: true,
      );

      check(rules.match(struct)).isNull;
      check(
        rules.keptMembersOf(struct).map((members) => members.selection),
      ).deepEquals([MemberSelection.structFields]);
    });

    test('an annotation whose package is unknown keeps nothing', () {
      final counter = ResolvedDeclaration(
        relativePath: 'lib/a.dart',
        symbol: symbol('Counter', kind: .class$),
        leadingMetadata: annotatedClass(
          'JSExport',
          package: 'dart:js_interop',
        ).leadingMetadata,
      );

      check(rules.match(counter)).isNull;
      check(rules.keptMembersOf(counter)).isEmpty;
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

    /// A function whose annotation has the tokens [leadingMetadata] and is
    /// declared in [package].
    ResolvedDeclaration annotatedFunction(
      List<SemanticToken> leadingMetadata, {
      String package = 'dart:core',
    }) => .new(
      relativePath: 'lib/a.dart',
      symbol: symbol('callback'),
      leadingMetadata: leadingMetadata,
      annotationPackages: {const .new(line: 0, character: 0): package},
    );

    test(
      "`@pragma('vm:entry-point')` keeps the declaration, with an import prefix, any quotes or a second argument",
      () {
        for (final leadingMetadata in [
          annotation('pragma', ["'vm:entry-point'"]),
          annotation('pragma', ['"vm:entry-point"'], prefix: 'core'),
          annotation('pragma', ["r'vm:entry-point'", "'call'"]),
        ]) {
          check(
            rules.match(annotatedFunction(leadingMetadata))?.reason,
            because: 'for ${leadingMetadata.map((t) => t.text).join()}',
          ).equals(
            "marked `@pragma('vm:entry-point')` for native code or reflection",
          );
        }
      },
    );

    test(
      "another `@pragma` value, `vm:entry-point` as a second argument and `@Deprecated('vm:entry-point')` keep nothing",
      () {
        for (final leadingMetadata in [
          annotation('pragma', ["'vm:prefer-inline'"]),
          annotation('pragma', ["'dart2js:noInline'", "'vm:entry-point'"]),
          annotation('Deprecated', ["'vm:entry-point'"]),
        ]) {
          check(
            rules.match(annotatedFunction(leadingMetadata)),
            because: 'for ${leadingMetadata.map((t) => t.text).join()}',
          ).isNull;
        }
      },
    );

    test('a `pragma` from another package keeps nothing', () {
      check(
        rules.match(
          annotatedFunction(
            annotation('pragma', ["'vm:entry-point'"]),
            package: 'app',
          ),
        ),
      ).isNull;
    });

    test('main is an entry point in every file, but not as a member', () {
      check(
        rules.match(declarationAt('bin/app.dart', symbol('main'), null))?.label,
      ).equals('main');
      check(
        rules.match(declarationAt('test/a_test.dart', symbol('main'), null)),
      ).isNotNull();
      check(
        rules.match(
          declarationAt('lib/a.dart', symbol('main', kind: .method), 'Runner'),
        ),
      ).isNull;
    });

    group('testExecutable', () {
      test('in a flutter_test_config.dart at any depth', () {
        for (final path in [
          'test/flutter_test_config.dart',
          'flutter_test_config.dart',
          'integration_test/nested/flutter_test_config.dart',
        ]) {
          final rule = rules.match(
            declarationAt(path, symbol('testExecutable'), null),
          );
          check(rule, because: 'for $path').isNotNull()
            ..has('label', (r) => r.label).equals('testExecutable')
            ..has(
              'reason',
              (r) => r.reason,
            ).isNotNull().contains('flutter test');
        }
      });

      test('whatever its shape — the bootstrap calls it regardless', () {
        check(
          rules.match(
            declarationAt(
              'test/flutter_test_config.dart',
              symbol('testExecutable', kind: .variable),
              null,
            ),
          ),
        ).isNotNull();
      });

      test('is not exempt in any other file', () {
        for (final path in [
          'test/test_config.dart',
          'test/my_flutter_test_config.dart',
        ]) {
          check(
            rules.match(declarationAt(path, symbol('testExecutable'), null)),
            because: 'for $path',
          ).isNull;
        }
      });

      test('is not exempt as a member', () {
        check(
          rules.match(
            declarationAt(
              'test/flutter_test_config.dart',
              symbol('testExecutable', kind: .method),
              'Config',
            ),
          ),
        ).isNull;
      });
    });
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
      final members = rules.keptMembersOf(endpoint).single;
      check(members).identicalTo(rule.members!);
      check(members.selection.includes(member('hello', .method))).isTrue;
      check(members.selection.includes(member('_helper', .method))).isFalse;
      check(members.selection.includes(member('name', .field))).isFalse;
    });
  });
}
