@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/finder_log.dart';

import '../support/package_config.dart';

/// A package whose config declares entry points and generated files:
/// - pubspec.yaml: dart_frog (`routes/`) and serverpod (`lib/endpoint.dart`);
/// - build.yaml: a builder factory (`lib/builder.dart`) writing `.stamp.dart`;
/// - l10n.yaml: gen-l10n output in `lib/l10n/`;
/// - annotations, config or not: `@JSExport` (`lib/js.dart`) and
///   `@reflectiveTest` (`test/reflective_test.dart`).
///
/// Beside them, declarations nothing calls stay reported.
/// The dependencies are not fetched. A `serverpod` package with only an
/// `Endpoint`, a `js` package with only a `JSExport` and a
/// `test_reflective_loader` package with only a `reflectiveTest` stand in for
/// the real ones, which ciach matches by name and package.
void main() {
  late Directory root;
  late Directory package;

  void write(String path, String contents) => File(p.join(package.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  setUp(() {
    root = .systemTemp.createTempSync('ciach_project_config_');
    package = Directory(p.join(root.path, 'server'))..createSync();
    write('pubspec.yaml', '''
name: server
environment: {sdk: ^3.10.0}
dependencies: {dart_frog: any, serverpod: any}
''');
    write(
      '.dart_tool/package_config.json',
      packageConfig({
        'server': '.',
        'serverpod': '../serverpod',
        'js': '../js',
        'test_reflective_loader': '../test_reflective_loader',
      }),
    );
    File(p.join(root.path, 'serverpod', 'lib', 'serverpod.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('abstract class Endpoint {}');
    File(p.join(root.path, 'js', 'lib', 'js.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
class JSExport {
  const JSExport();
}
''');
    File(
        p.join(
          root.path,
          'test_reflective_loader',
          'lib',
          'test_reflective_loader.dart',
        ),
      )
      ..createSync(recursive: true)
      ..writeAsStringSync('''
const reflectiveTest = Object();

void defineReflectiveTests<T>() {}
''');
    write('build.yaml', '''
builders:
  stamp:
    import: package:server/builder.dart
    builder_factories: [stampBuilder]
    build_extensions: {.dart: [.stamp.dart]}
    auto_apply: root_package
    build_to: source
''');
    write('l10n.yaml', 'output-localization-file: strings.dart');
    write('lib/endpoint.dart', '''
import 'package:serverpod/serverpod.dart';

class GreetingEndpoint extends Endpoint {
  String hello(String name) => name;

  void _unusedHelper() {}
}

/// Extends `Endpoint` through `GreetingEndpoint`.
class LoudGreetingEndpoint extends GreetingEndpoint {
  String shout(String name) => name;
}

class NotAnEndpoint {
  void hello() {}
}
''');
    write('lib/local_endpoint.dart', '''
/// Not Serverpod's `Endpoint`.
class Endpoint {}

class LocalEndpoint extends Endpoint {
  void hello() {}
}

void main() => LocalEndpoint();
''');
    write('lib/builder.dart', '''
Object stampBuilder(Object options) => options;

Object unusedBuilderHelper() => 0;
''');
    write('lib/model.stamp.dart', 'class StampOutput {}');
    write('lib/l10n/strings.dart', '''
abstract class Strings {
  Strings(String locale) : localeName = locale;

  final String localeName;

  static Strings? of(Object context) => null;

  static const Object delegate = _StringsDelegate();

  static const List<Object> localizationsDelegates = [delegate];

  static const List<String> supportedLocales = ['en'];

  String get unusedMessage;

  String unusedGreeting(String name);
}

class _StringsDelegate {
  const _StringsDelegate();

  Strings load(String locale) => lookupStrings(locale);
}

Strings lookupStrings(String locale) => throw UnsupportedError(locale);

/// A getter outside the localizations class, which is not a message.
String get unusedTopLevelGetter => '';
''');
    write('lib/l10n/strings_pl.dart', 'class StringsPl {}');
    write('lib/js.dart', '''
import 'package:js/js.dart';

@JSExport()
class Counter {
  int value = 0;

  void increment() => value++;

  void _neverCalled() {}
}

class Partial {
  @JSExport()
  void exported() {}

  void notExported() {}
}

void usePartial() => Partial();
''');
    write('lib/local_js.dart', '''
class JSExport {
  const JSExport();
}

/// Annotated with a `JSExport` that the `js` package doesn't declare.
@JSExport()
class LocalCounter {}
''');
    write('test/reflective_test.dart', '''
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() => defineReflectiveTests<ParserTest>();

@reflectiveTest
class ParserTest {
  void setUp() {}

  void test_parses() {}

  void helper() {}
}
''');
    write('routes/index.dart', '''
Object onRequest(Object context) => context;

void unusedRouteHelper() {}
''');
  });

  tearDown(() => root.deleteSync(recursive: true));

  FinderOptions detected() {
    final config = ProjectConfig.read(package.path);
    return .new(
      rootPath: package.path,
      // Lists `Partial.notExported` rather than `Partial`, whose only user
      // is dead too.
      transitive: false,
      entryPoints: config.entryPoints,
      additionalGeneratedGlobs: config.generatedGlobs,
    );
  }

  test('declarations the project config names are not reported, and why', () async {
    final lines = finderLog(.FINE);

    final result = await Ciach(detected()).run();

    expect(
      {for (final d in result.unused) '${d.filePath}:${d.qualifiedName}'},
      {
        'lib/endpoint.dart:GreetingEndpoint._unusedHelper',
        // Reported without its member.
        'lib/endpoint.dart:NotAnEndpoint',
        'lib/local_endpoint.dart:LocalEndpoint.hello',
        'lib/builder.dart:unusedBuilderHelper',
        'lib/js.dart:Counter._neverCalled',
        'lib/js.dart:Partial.notExported',
        'lib/js.dart:usePartial',
        'lib/local_js.dart:LocalCounter',
        'test/reflective_test.dart:ParserTest.helper',
        'routes/index.dart:unusedRouteHelper',
      },
    );
    expect(
      lines,
      containsAll(const [
        'Skipped lib/endpoint.dart:4 GreetingEndpoint.hello: called by the Serverpod dispatcher.',
        'Skipped lib/endpoint.dart:11 LoudGreetingEndpoint.shout: called by the Serverpod dispatcher.',
        'Skipped routes/index.dart:1 onRequest: called by dart_frog.',
      ]),
    );
  });

  test('without them, it is all reported', () async {
    final result = await Ciach(.new(rootPath: package.path)).run();
    final unused = {
      for (final d in result.unused) '${d.filePath}:${d.qualifiedName}',
    };

    expect(
      unused,
      containsAll([
        'lib/builder.dart:stampBuilder',
        'lib/model.stamp.dart:StampOutput',
        'lib/l10n/strings_pl.dart:StringsPl',
        'routes/index.dart:onRequest',
      ]),
    );
    // Annotations need no config.
    expect(unused, isNot(contains('lib/js.dart:Counter')));
  });

  test(
    'by default, the messages of the gen-l10n template are reported, report-only',
    () async {
      final resolved = resolveOptions(
        resolveConfiguration([
          package.path,
          '--exported-packages=',
        ], const .empty()),
        progressDefault: false,
        detectedCi: null,
      );
      final result = await Ciach(resolved.finderOptions()).run();
      final translations = result.unused
          .where((d) => d.filePath.startsWith('lib/l10n/'))
          .toList();

      // The code gen-l10n writes around the messages is not reported.
      expect(translations.map((d) => d.qualifiedName), [
        'Strings.unusedMessage',
        'Strings.unusedGreeting',
      ]);
      for (final d in translations) {
        expect(d.removalBlocked, isTrue);
        expect(d.hint, contains('remove the message from lib/l10n/app_en.arb'));
      }
    },
  );

  group('a scan of a directory in the package', () {
    Future<Map<String, String?>> scan(
      String directory, {
      List<String> arguments = const [],
      ConfigFile config = const .empty(),
    }) async {
      final resolved = resolveOptions(
        resolveConfiguration([
          p.join(package.path, directory),
          ...arguments,
        ], config),
        progressDefault: false,
        detectedCi: null,
      );
      final result = await Ciach(resolved.finderOptions()).run();
      return {
        for (final d in result.unused)
          '${d.filePath}:${d.qualifiedName}': d.hint,
      };
    }

    test('finds in it what a scan of the package finds in it', () async {
      final whole = await scan('.');

      for (final directory in ['lib', 'lib/l10n', 'routes']) {
        expect(await scan(directory), {
          for (final MapEntry(:key, :value) in whole.entries)
            if (key.startsWith('$directory/'))
              key.substring(directory.length + 1): value,
        }, reason: directory);
      }
    });

    test('leaves out the API of its package when it is exported', () async {
      write('lib/api.dart', "export 'src/shown.dart';\n");
      write('lib/src/shown.dart', 'void shown() {}\n');
      write('lib/src/hidden.dart', 'void hidden() {}\n');

      expect(await scan('lib/src', arguments: ['--exported-packages=**']), {
        'hidden.dart:hidden': null,
      });
    });

    test("takes the user's globs from the scanned directory", () async {
      write('lib/a/[b]/kept.dart', 'void keptByRule() {}\nvoid dead() {}\n');
      write('lib/a/[b]/excluded/file.dart', 'void excluded() {}\n');
      write('lib/a/[b]/written.dart', 'void written() {}\n');

      expect(
        await scan(
          'lib/a/[b]',
          arguments: [
            '--exclude=excluded/**',
            '--generated-glob=written.dart',
            '--include=**',
          ],
          config: .parse(
            'entry-points: [{name: keptByRule, glob: kept.dart}]',
            origin: 'ciach.yaml',
          ),
        ),
        {'kept.dart:dead': null},
      );
    });
  });
}
