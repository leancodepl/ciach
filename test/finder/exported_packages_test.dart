@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/finder_log.dart';
import '../support/package_config.dart';
import '../support/temp_dir.dart';

/// Two packages side by side, neither using its own API: `shared` is imported
/// from outside the analysis, and `app` only by what is inside it. Each API
/// holds a function, and a class with a member that it exports from `src/` by
/// a `show`.
void main() {
  late Directory root;

  void write(String path, String contents) => root.write(path, contents);

  setUpAll(() {
    root = createTempDir();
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

  Future<Set<String>> unused(FinderOptions options) async {
    final result = await Ciach(options).run();
    return {for (final d in result.unused) d.name};
  }

  test("by default, every package's API is checked", () async {
    check(await unused(.new(rootPath: root.path))).deepEquals({
      'sharedApi',
      'sharedMember',
      'sharedInternals',
      'appApi',
      'appMember',
      'appInternals',
    });
  });

  test("'**' leaves out every package's exported API", () async {
    check(
      await unused(.new(rootPath: root.path, exportedPackages: ['**'])),
    ).deepEquals({'sharedInternals', 'appInternals'});
  });

  test("only the listed packages' exported API is left out", () async {
    final lines = finderLog(.CONFIG);

    check(
      await unused(.new(rootPath: root.path, exportedPackages: ['shared'])),
    ).deepEquals({'sharedInternals', 'appApi', 'appMember', 'appInternals'});
    check(lines)
      ..contains(
        'shared is in `exported-packages`: what other packages can import is left out.',
      )
      ..contains('app is not in `exported-packages`: its API is checked.')
      ..not(.it()..any(.it()..startsWith('The scanned package')));
  });

  test(
    'with `--no-public`, a public declaration that the exported API leaves out is not reported',
    () async {
      check(
        await unused(
          .new(
            rootPath: root.path,
            includePublic: false,
            exportedPackages: ['**'],
          ),
        ),
      ).isEmpty;
    },
  );
}
