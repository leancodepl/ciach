@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/workspace/public_api.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory root;

  void write(String path, String contents) => root.write(path, contents);

  String path(String relative) => p.normalize(p.join(root.path, relative));

  /// Checks whether [api] exposes each name of each file in [expected].
  void checkExposed(PublicApi api, Map<(String, String), bool> expected) =>
      check({
        for (final (file, name) in expected.keys)
          (file, name): api.exposes(path(file), name),
      }).deepEquals(expected);

  setUp(() {
    root = createTempDir();
    write('pubspec.yaml', '''
name: lib_pkg
version: 1.0.0
environment:
  sdk: ^3.10.0
''');
    write('.dart_tool/package_config.json', packageConfig({'lib_pkg': '.'}));
  });

  group('PublicApi.scan', () {
    test('every library under lib/ outside lib/src/ is public', () {
      write('lib/lib_pkg.dart', 'void a() {}');
      write('lib/extra/more.dart', 'void b() {}');
      write('lib/src/hidden.dart', 'void c() {}');
      write('bin/tool.dart', 'void d() {}');

      final api = PublicApi.scan(root.path, exportedPackages: ['**']);

      checkExposed(api, {
        ('lib/lib_pkg.dart', 'a'): true,
        ('lib/extra/more.dart', 'b'): true,
        ('lib/src/hidden.dart', 'c'): false,
        ('bin/tool.dart', 'd'): false,
      });
    });

    test('every export on a line makes its library public', () {
      write('lib/lib_pkg.dart', "export 'src/a.dart'; export 'src/b.dart';");
      write('lib/src/a.dart', 'void a() {}');
      write('lib/src/b.dart', 'void b() {}');

      final api = PublicApi.scan(root.path, exportedPackages: ['**']);

      checkExposed(api, {
        ('lib/src/a.dart', 'a'): true,
        ('lib/src/b.dart', 'b'): true,
      });
    });

    test('an export whose URI is split into two strings is followed', () {
      write('lib/lib_pkg.dart', "export 'src/' 'a.dart' show A;");
      write('lib/src/a.dart', 'class A {} class B {}');

      final api = PublicApi.scan(root.path, exportedPackages: ['**']);

      check(api.exposes(path('lib/src/a.dart'), 'A')).isTrue;
      check(api.exposes(path('lib/src/a.dart'), 'B')).isFalse;
    });

    test('exports are followed transitively through show and hide', () {
      write('lib/a.dart', '''
// export 'src/commented.dart';
export 'src/shown.dart' show A;
export 'package:lib_pkg/src/hidden.dart' hide H;
export 'src/chain.dart' show D, E, F;
export 'src/stub.dart' if (dart.library.io) 'src/io.dart';
''');
      write('lib/b.dart', "export 'src/shown.dart' show B;");
      write('lib/src/chain.dart', "export 'deep.dart' hide E;");
      write('lib/src/deep.dart', "export 'chain.dart';");

      final api = PublicApi.scan(root.path, exportedPackages: ['**']);

      checkExposed(api, {
        ('lib/src/commented.dart', 'X'): false,
        ('lib/src/shown.dart', 'A'): true,
        ('lib/src/shown.dart', 'B'): true,
        ('lib/src/shown.dart', 'C'): false,
        ('lib/src/hidden.dart', 'H'): false,
        ('lib/src/hidden.dart', 'G'): true,
        ('lib/src/deep.dart', 'D'): true,
        ('lib/src/deep.dart', 'E'): false,
        ('lib/src/deep.dart', 'G'): false,
        ('lib/src/io.dart', 'f'): true,
      });
    });

    test('a part shares its library visibility', () {
      write('lib/lib_pkg.dart', "part 'src/part.dart';");
      write('lib/src/part.dart', "part of '../lib_pkg.dart';");

      final api = PublicApi.scan(root.path, exportedPackages: ['**']);

      check(api.exposes(path('lib/src/part.dart'), 'A')).isTrue;
    });

    test('a part of a part shares its library visibility', () {
      write('lib/lib_pkg.dart', "part 'src/a.dart';");
      write('lib/src/a.dart', "part of '../lib_pkg.dart';\npart 'b.dart';");
      write('lib/src/b.dart', "part of 'a.dart';");

      final api = PublicApi.scan(root.path, exportedPackages: ['**']);

      check(api.exposes(path('lib/src/b.dart'), 'B')).isTrue;
    });

    test('a part outside lib/src/ of a private library is private', () {
      write('lib/src/impl.dart', "part '../gen/impl.g.dart';");
      write('lib/gen/impl.g.dart', "part of '../src/impl.dart';");

      final api = PublicApi.scan(root.path, exportedPackages: ['**']);

      check(api.exposes(path('lib/gen/impl.g.dart'), 'A')).isFalse;
    });

    test('a nested package has its own public libraries', () {
      write('example/pubspec.yaml', 'name: example_app');
      write(
        'example/.dart_tool/package_config.json',
        packageConfig({'example_app': '.'}),
      );
      write(
        'example/lib/main.dart',
        "export 'package:example_app/src/a.dart';",
      );
      write('example/lib/src/b.dart', 'void b() {}');
      write('example/bin/run.dart', 'void run() {}');

      final api = PublicApi.scan(root.path, exportedPackages: ['**']);

      checkExposed(api, {
        ('example/lib/main.dart', 'plugin'): true,
        ('example/lib/src/a.dart', 'A'): true,
        ('example/lib/src/b.dart', 'b'): false,
        ('example/bin/run.dart', 'run'): false,
      });
    });

    test('packages sharing a name all have public libraries', () {
      write('a/pubspec.yaml', 'name: twin');
      write('a/lib/a.dart', 'void a() {}');
      write('b/pubspec.yaml', 'name: twin');
      write('b/lib/b.dart', 'void b() {}');

      final api = PublicApi.scan(root.path, exportedPackages: ['**']);

      checkExposed(api, {
        ('a/lib/a.dart', 'a'): true,
        ('b/lib/b.dart', 'b'): true,
      });
    });
  });
}
