@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/finder_log.dart';
import '../support/package_config.dart';

/// Two packages side by side, neither using its own API: `shared` is imported
/// from outside the analysis, and `app` only by what is inside it. Each API
/// holds a function, and a class with a member that it exports from `src/` by
/// a `show`.
void main() {
  late Directory root;

  void write(String path, String contents) => File(p.join(root.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  setUpAll(() {
    root = .systemTemp.createTempSync('ciach_exported_packages_');
    for (final name in ['shared', 'app']) {
      write('$name/.dart_tool/package_config.json', packageConfig({name: '.'}));
      write('$name/pubspec.yaml', '''
name: $name
environment: {sdk: ^3.10.0}
''');
      write('$name/lib/$name.dart', '''
export 'src/box.dart' show ${name}Box;

void ${name}Api() {}
''');
      write('$name/lib/src/box.dart', '''
class ${name}Box {
  void ${name}Member() {}
}
''');
      write('$name/lib/src/hidden.dart', 'void ${name}Internals() {}');
    }
    // A workspace root has no API, so no verdict either.
    write('pubspec.yaml', 'name: _');
  });

  tearDownAll(() => root.deleteSync(recursive: true));

  Future<Set<String>> unused(FinderOptions options) async {
    final result = await Ciach(options).run();
    return {for (final d in result.unused) d.name};
  }

  test("by default, every package's API is checked", () async {
    expect(await unused(.new(rootPath: root.path)), {
      'sharedApi',
      'sharedMember',
      'sharedInternals',
      'appApi',
      'appMember',
      'appInternals',
    });
  });

  test("'**' leaves out every package's exported API", () async {
    expect(await unused(.new(rootPath: root.path, exportedPackages: ['**'])), {
      'sharedInternals',
      'appInternals',
    });
  });

  test("only the listed packages' exported API is left out", () async {
    final lines = finderLog(.CONFIG);

    expect(
      await unused(.new(rootPath: root.path, exportedPackages: ['shared'])),
      {'sharedInternals', 'appApi', 'appMember', 'appInternals'},
    );
    expect(
      lines,
      containsAll(const [
        'shared is in `exported-packages`: what other packages can import is left out.',
        'app is not in `exported-packages`: its API is checked.',
      ]),
    );
    expect(lines, isNot(contains(startsWith('The scanned package'))));
  });

  test(
    'with `--no-public`, a public declaration that the exported API leaves out is not reported',
    () async {
      expect(
        await unused(
          .new(
            rootPath: root.path,
            includePublic: false,
            exportedPackages: ['**'],
          ),
        ),
        isEmpty,
      );
    },
  );
}
