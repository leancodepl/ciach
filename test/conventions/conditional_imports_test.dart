import 'dart:io';

import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/test.dart';

import '../support/declarations.dart';

void main() {
  late Directory package;

  setUp(() {
    package = .systemTemp.createTempSync('ciach_conditional_imports_');
    File(p.join(package.path, 'pubspec.yaml')).writeAsStringSync('name: pkg');
  });

  tearDown(() => package.deleteSync(recursive: true));

  void write(String path, String content) => File(p.join(package.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  String path(String relative) => p.join(package.path, 'lib', relative);

  Set<String> counterpartsOf(String relative) => {
    for (final file in ConditionalImports.scan(
      rootPath: package.path,
      analysisRoot: package.path,
    ).counterpartFilesOf(path(relative)))
      p.relative(file, from: p.join(package.path, 'lib')),
  };

  test('the default file and the file of every if clause are counterparts', () {
    write('lib/a.dart', '''
import 'stub.dart'
    if (dart.library.io) 'io.dart'
    if (dart.library.js_interop) 'web.dart' as impl;
''');

    expect(counterpartsOf('web.dart'), {'stub.dart', 'io.dart'});
    expect(counterpartsOf('stub.dart'), {'io.dart', 'web.dart'});
  });

  test('a conditional import after another directive on the line counts', () {
    write('lib/a.dart', '''
import 'dart:io'; import 'io.dart' if (dart.library.js_interop) 'web.dart';
''');

    expect(counterpartsOf('web.dart'), {'io.dart'});
  });

  test('the variants of one directive are not counterparts of another', () {
    write('lib/a.dart', '''
export 'io.dart' if (dart.library.js_interop) "web.dart" show f;
''');
    write('lib/b.dart', '''
import 'web.dart' if (dart.library.ffi) 'native.dart';
''');

    expect(counterpartsOf('web.dart'), {'io.dart', 'native.dart'});
    expect(counterpartsOf('io.dart'), {'web.dart'});
  });

  test('a variant includes its parts and the files it exports', () {
    write('lib/a.dart', '''
import 'io.dart' if (dart.library.js_interop) 'web.dart';
''');
    write('lib/io.dart', '''
export 'src/io_impl.dart';
import 'src/helper.dart';
part 'io_part.dart';
''');
    write('lib/src/io_impl.dart', 'void f() {}');
    write('lib/src/helper.dart', 'void g() {}');
    write('lib/io_part.dart', "part of 'io.dart';");

    expect(counterpartsOf('web.dart'), {
      'io.dart',
      'src/io_impl.dart',
      'io_part.dart',
    });
    expect(counterpartsOf('src/io_impl.dart'), {'web.dart'});
  });

  test('a string compared in the condition is not a variant', () {
    write('lib/a.dart', '''
import 'stub.dart' if (dart.library.io == 'true') 'io.dart';
''');

    expect(counterpartsOf('stub.dart'), {'io.dart'});
  });

  test('a commented-out directive and a plain import are ignored', () {
    write('lib/a.dart', '''
// import 'stub.dart' if (dart.library.io) 'io.dart';
import 'plain.dart';
''');

    expect(
      ConditionalImports.scan(
        rootPath: package.path,
        analysisRoot: package.path,
      ).contains(path('stub.dart')),
      isFalse,
    );
    expect(counterpartsOf('plain.dart'), isEmpty);
  });

  test(
    'a package in a directory that a scan of the analysis root skips is read',
    () {
      write('build/lib/a.dart', '''
import 'io.dart' if (dart.library.js_interop) 'web.dart';
''');
      final web = p.join(package.path, 'build', 'lib', 'web.dart');

      final imports = ConditionalImports.scan(
        rootPath: p.join(package.path, 'build'),
        analysisRoot: package.path,
      );

      expect(imports.contains(web), isTrue);
    },
  );

  test(
    'a member pairs by its type and its name, a top-level declaration by its name',
    () {
      const expected = {
        ('open', SymbolKind.method, 'Web'): 'Web.open',
        ('isWeb', SymbolKind.function, null): 'isWeb',
      };
      expect({
        for (final (name, kind, container) in expected.keys)
          (name, kind, container): ConditionalImports.pairingName(
            symbol(name, kind: kind),
            container,
          ),
      }, expected);
    },
  );
}
