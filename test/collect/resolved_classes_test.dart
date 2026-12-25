/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/src/collect/resolved_classes.dart';
import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show DocumentSymbol;
import 'package:test/test.dart';

import '../support/package_config.dart';

void main() {
  late Directory tempDir;
  late LspClient client;

  setUpAll(() async {
    tempDir = .systemTemp.createTempSync('ciach_resolved_classes_');
    File(p.join(tempDir.path, '.dart_tool', 'package_config.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(packageConfig({'app': '.'}));
    File(p.join(tempDir.path, 'lib', 'ffi.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync("export 'dart:ffi';\n");
    File(p.join(tempDir.path, 'lib', 'previews.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
class Preview {
  const Preview();
  const Preview.named();
  const Preview.titled(String title, [String? subtitle]);
}

class DarkPreview extends Preview {
  const DarkPreview();
}

mixin Themed {}

class ThemedPreview with Themed implements DarkPreview {
  const ThemedPreview();
}

const preview = Preview();

const sameAsPreview = preview;

const heldPreview = Holder.held;

const previewList = [Preview()];

const titledPreview = Preview.titled('held');

const sameAsTitled = titledPreview;

const twoTitles = Preview.titled('held', 'second');

class Typed<T> extends Preview {
  const Typed();
}

typedef AliasPreview = DarkPreview;

typedef AliasOfAlias = AliasPreview;

typedef AliasTyped<T extends Object> = Typed<T>;

class Holder {
  static const held = DarkPreview();
}
''');
    client = await LspClient.start();
    await client.initialize(tempDir.uri);
    await client.waitForAnalysisComplete();
  });

  tearDownAll(() async {
    await client.dispose();
    tempDir.deleteSync(recursive: true);
  });

  /// Writes [source] to a file in the package, resolves it for [rules], and
  /// returns the file's path and its document symbols and semantic tokens
  /// with what [ResolvedClasses] made of them.
  Future<
    ({
      String path,
      List<DocumentSymbol> symbols,
      List<SemanticToken> tokens,
      ResolvedClasses classes,
    })
  >
  resolve(String source, List<EntryPoint> rules) async {
    final path = p.join(tempDir.path, 'lib', 'uses.dart');
    File(path).writeAsStringSync(source);
    client.didOpen(File(path).uri, source);
    final sources = SourceIndex();
    final tokens = await sources.semanticTokensOf(client, path);
    final symbols = await client.documentSymbol(File(path).uri);
    final classes = ResolvedClasses(sources, .new(rules));
    await classes.resolve(client, path, 'lib/uses.dart', tokens, symbols);
    return (path: path, symbols: symbols, tokens: tokens, classes: classes);
  }

  const object = ResolvedClass('Object', null);
  ResolvedClass app(String name) => .new(name, 'app');

  /// The class [type] from the package `app` that an annotation creates,
  /// whose supertypes are [supertypes] and `Object`.
  AnnotationClass annotationClass(
    String type,
    List<String> supertypes, {
    String? argument,
  }) => .new(app(type), {
    for (final supertype in supertypes) app(supertype),
    object,
  }, argument: argument);

  final rule = EntryPoint.annotationNamed(
    'Preview',
    packages: const {'app'},
    matchesClass: true,
    reason: 'shown',
  );

  test(
    'resolves the class of each annotation with all its supertypes',
    () async {
      const source = '''
import 'previews.dart';
import 'previews.dart' as previews;

@Preview() void a() {}
@DarkPreview() void b() {}
@ThemedPreview() void c() {}
@previews.DarkPreview() void d() {}
@Preview.named() void e() {}
@preview void f() {}
@override void g() {}
void h() {}
@Typed<int>() void i() {}
@AliasPreview() void j() {}
@previews.AliasOfAlias() void k() {}
@AliasTyped<int>() void l() {}
@Typed<AliasPreview>() void m() {}
@Holder.held void n() {}
@previews.preview void o() {}
@sameAsPreview void p() {}
@heldPreview void q() {}
@previewList void r() {}
@previews.Preview.named() void s() {}
@previews.Holder.held void t() {}
''';
      final (:path, :tokens, :classes, symbols: _) = await resolve(source, [
        rule,
      ]);

      expect(
        {
          for (final (line, _) in source.split('\n').indexed)
            line: classes.annotationClassesOf(
              path,
              tokens.where((token) => token.line == line),
            ),
        },
        {
          0: isEmpty,
          1: isEmpty,
          2: isEmpty,
          3: [annotationClass('Preview', [])],
          4: [
            annotationClass('DarkPreview', ['Preview']),
          ],
          5: [
            annotationClass('ThemedPreview', [
              'Themed',
              'DarkPreview',
              'Preview',
            ]),
          ],
          6: [
            annotationClass('DarkPreview', ['Preview']),
          ],
          7: [annotationClass('Preview', [])],
          8: [annotationClass('Preview', [])],
          // `override` is an object of the private class `_Override`.
          9: [
            AnnotationClass(const .new('_Override', null), {object}),
          ],
          10: isEmpty,
          // The name of a generic class has no type parameters.
          11: [
            annotationClass('Typed', ['Preview']),
          ],
          // A typedef stands for the class that it names.
          12: [
            annotationClass('DarkPreview', ['Preview']),
          ],
          13: [
            annotationClass('DarkPreview', ['Preview']),
          ],
          14: [
            annotationClass('Typed', ['Preview']),
          ],
          // A typedef in the type arguments is not the annotation's class.
          15: [
            annotationClass('Typed', ['Preview']),
          ],
          // A static constant, not a constructor of `Holder`.
          16: [
            annotationClass('DarkPreview', ['Preview']),
          ],
          17: [annotationClass('Preview', [])],
          // A constant that holds another one.
          18: [annotationClass('Preview', [])],
          19: [
            annotationClass('DarkPreview', ['Preview']),
          ],
          // A list is not created by a constructor call.
          20: isEmpty,
          // A named constructor of a prefixed class.
          21: [annotationClass('Preview', [])],
          // A static constant of a prefixed class.
          22: [
            annotationClass('DarkPreview', ['Preview']),
          ],
          23: isEmpty,
        },
      );
    },
  );

  test(
    'records the first argument of the constructor call, at the `@` or in the value of a constant',
    () async {
      final (:path, :tokens, :classes, symbols: _) = await resolve(
        '''
import 'previews.dart';

@Preview.titled('shown') void a() {}
@titledPreview void b() {}
@sameAsTitled void c() {}
@twoTitles void d() {}
@Preview() void e() {}
''',
        [rule],
      );

      expect(
        [
          for (final line in [2, 3, 4, 5, 6])
            classes.annotationClassesOf(
              path,
              tokens.where((t) => t.line == line),
            ),
        ],
        [
          [annotationClass('Preview', [], argument: 'shown')],
          [annotationClass('Preview', [], argument: 'held')],
          // A constant that holds another one.
          [annotationClass('Preview', [], argument: 'held')],
          [annotationClass('Preview', [], argument: 'held')],
          [annotationClass('Preview', [])],
        ],
      );
    },
  );

  test(
    'resolves no annotations for rules that match the name after the `@`',
    () async {
      final (:path, :tokens, :classes, symbols: _) = await resolve(
        '''
import 'previews.dart';

@preview void a() {}
@Preview() void b() {}
''',
        [
          .annotationNamed('Preview', packages: const {'app'}, reason: 'shown'),
        ],
      );

      expect(
        [
          for (final line in [2, 3])
            classes.annotationClassesOf(
              path,
              tokens.where((t) => t.line == line),
            ),
        ],
        [isEmpty, isEmpty],
      );
    },
  );

  test(
    'resolves the supertypes of each class with an `extends`, `with` or `implements` clause or a bound, and none of a class without one',
    () async {
      final (:path, :symbols, classes: resolved, tokens: _) = await resolve(
        '''
import 'previews.dart';

class Shown extends DarkPreview {
  const Shown();
}

class Implementing implements Preview {}

mixin Themed {}

class Mixing with Themed {}

class Bounded<T extends num> {}

class Plain {}

void notAClass() {}
''',
        [.publicMethodsOfSubtypes('Preview', reason: 'called')],
      );

      expect(
        {
          for (final symbol in symbols)
            symbol.name: resolved.supertypesOf(path, symbol),
        },
        {
          'Shown': {app('DarkPreview'), app('Preview'), object},
          'Implementing': {app('Preview'), object},
          'Themed': isEmpty,
          'Mixing': {app('Themed'), object},
          'Bounded': {object},
          'Plain': isEmpty,
          'notAClass': isEmpty,
        },
      );
    },
  );

  test(
    'recognizes the classes that extend `Struct` or `Union` from `dart:ffi`, and those that may do it',
    () async {
      final (:path, :symbols, classes: resolved, tokens: _) = await resolve('''
import 'ffi.dart' as ffi;

typedef Alias = ffi.Struct;

final class Exported extends ffi.Struct { external ffi.Pointer<ffi.Void> a; }

final class Aliased extends Alias { external ffi.Pointer<ffi.Void> a; }

final class Overlay extends ffi.Union { external ffi.Pointer<ffi.Void> a; }

final class Unresolved extends Missing { external int a; }

final class PartlyResolved extends Missing implements Plain { external int a; }

class Plain {}

base class Struct {}

base class Lookalike extends Struct { external int a; }

class NoClause { external int a; }

class Shown extends Struct { int a = 1; }
''', const []);

      expect(
        {
          for (final symbol in symbols)
            if (resolved.isStruct(path, symbol)) symbol.name,
        },
        {'Exported', 'Aliased', 'Overlay', 'Unresolved', 'PartlyResolved'},
      );
    },
  );
}
