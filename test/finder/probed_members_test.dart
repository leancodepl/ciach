/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/package_config.dart';
import '../support/temp_dir.dart';

/// An exported package whose `lib/src/helper.dart` type no other package can
/// reach, so the uses of its members are looked up where the type is named.
/// The first use of `Helper.run` is in dead code, the second is live. The only
/// use of `Helper.stop` is in dead code. `Helper.close` is used in dead code
/// and live in `bin/main.dart`, which doesn't name `Helper`.
void main() {
  late Directory root;

  void write(String path, String contents) => root.write(path, contents);

  setUpAll(() {
    root = createTempDir();
    write('.dart_tool/package_config.json', packageConfig({'demo': '.'}));
    write('pubspec.yaml', '''
name: demo
environment: {sdk: ^3.10.0}
''');
    write('lib/demo.dart', '''
import 'src/helper.dart';

void _dead() => Helper()
  ..run()
  ..stop()
  ..close();

void live() => Helper().run();
''');
    write('lib/src/helper.dart', '''
class Helper {
  void run() {}

  void stop() {}

  void close() {}
}
''');
    write('bin/make.dart', '''
import 'package:demo/src/helper.dart';

Helper make() => Helper();
''');
    write('bin/main.dart', '''
import 'make.dart';

void main() => make().close();
''');
  });

  test(
    'members used in dead code and live elsewhere are used, with no '
    'recovered reference, and a member used only in dead code is unused',
    () async {
      final result = await Ciach(
        .new(rootPath: root.path, exportedPackages: const ['**']),
      ).run();
      check(result)
        ..unused.qualifiedNames.deepEquals(['_dead', 'Helper.stop'])
        ..has('recoveredReferences', (f) => f.recoveredReferences).isEmpty;
    },
  );

  test(
    "a member used in dead code and live only in an excluded file that doesn't name its type is used",
    () async {
      final result = await Ciach(
        .new(
          rootPath: root.path,
          exportedPackages: const ['**'],
          excludeGlobs: const ['bin/**'],
        ),
      ).run();
      check(
        result.unused.map((d) => d.qualifiedName),
      ).deepEquals(['_dead', 'Helper.stop']);
    },
  );
}
