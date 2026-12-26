import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/scaffolding.dart';

import '../support/declarations.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory package;

  setUp(() => package = createTempDir()..write('pubspec.yaml', 'name: pkg'));

  String path(String relative) => p.join(package.path, 'lib', relative);

  Set<String> counterpartsOf(String relative) => {
    for (final file in ConditionalImports.scan(
      dartFilesUnder(rootPath: package.path, analysisRoot: package.path),
    ).counterpartFilesOf(path(relative)))
      p.relative(file, from: p.join(package.path, 'lib')),
  };

  test('the default file and the file of every if clause are counterparts', () {
    package.write('lib/a.dart', '''
import 'stub.dart'
    if (dart.library.io) 'io.dart'
    if (dart.library.js_interop) 'web.dart' as impl;
''');

    check(counterpartsOf('web.dart')).deepEquals({'stub.dart', 'io.dart'});
    check(counterpartsOf('stub.dart')).deepEquals({'io.dart', 'web.dart'});
  });

  test('a conditional import after another directive on the line counts', () {
    package.write('lib/a.dart', '''
import 'dart:io'; import 'io.dart' if (dart.library.js_interop) 'web.dart';
''');

    check(counterpartsOf('web.dart')).deepEquals({'io.dart'});
  });

  test('the variants of one directive are not counterparts of another', () {
    package
      ..write('lib/a.dart', '''
export 'io.dart' if (dart.library.js_interop) "web.dart" show f;
''')
      ..write('lib/b.dart', '''
import 'web.dart' if (dart.library.ffi) 'native.dart';
''');

    check(counterpartsOf('web.dart')).deepEquals({'io.dart', 'native.dart'});
    check(counterpartsOf('io.dart')).deepEquals({'web.dart'});
  });

  test('a variant includes its parts and the files it exports', () {
    package
      ..write('lib/a.dart', '''
import 'io.dart' if (dart.library.js_interop) 'web.dart';
''')
      ..write('lib/io.dart', '''
export 'src/io_impl.dart';
import 'src/helper.dart';
part 'io_part.dart';
''')
      ..write('lib/src/io_impl.dart', 'void f() {}')
      ..write('lib/src/helper.dart', 'void g() {}')
      ..write('lib/io_part.dart', "part of 'io.dart';");

    check(
      counterpartsOf('web.dart'),
    ).deepEquals({'io.dart', 'src/io_impl.dart', 'io_part.dart'});
    check(counterpartsOf('src/io_impl.dart')).deepEquals({'web.dart'});
  });

  test('a string compared in the condition is not a variant', () {
    package.write('lib/a.dart', '''
import 'stub.dart' if (dart.library.io == 'true') 'io.dart';
''');

    check(counterpartsOf('stub.dart')).deepEquals({'io.dart'});
  });

  test('a commented-out directive and a plain import are ignored', () {
    package.write('lib/a.dart', '''
// import 'stub.dart' if (dart.library.io) 'io.dart';
import 'plain.dart';
''');

    check(
      ConditionalImports.scan(
        dartFilesUnder(rootPath: package.path, analysisRoot: package.path),
      ).contains(path('stub.dart')),
    ).isFalse;
    check(counterpartsOf('plain.dart')).isEmpty;
  });

  test(
    'a package in a directory that a scan of the analysis root skips is read',
    () {
      package.write('build/lib/a.dart', '''
import 'io.dart' if (dart.library.js_interop) 'web.dart';
''');
      final web = p.join(package.path, 'build', 'lib', 'web.dart');

      final imports = ConditionalImports.scan(
        dartFilesUnder(
          rootPath: p.join(package.path, 'build'),
          analysisRoot: package.path,
        ),
      );

      check(imports.contains(web)).isTrue;
    },
  );

  test(
    'a member pairs by its type and its name, a top-level declaration by its name',
    () {
      const expected = {
        ('open', SymbolKind.method, 'Web'): 'Web.open',
        ('isWeb', SymbolKind.function, null): 'isWeb',
      };
      check({
        for (final (name, kind, container) in expected.keys)
          (name, kind, container): ConditionalImports.pairingName(
            symbol(name, kind: kind),
            container,
          ),
      }).deepEquals(expected);
    },
  );
}
