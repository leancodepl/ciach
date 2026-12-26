/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/temp_package.dart';

/// An exported package with an internal `Helper` type in two variants of a
/// conditional import. The server resolves every use to `helper_io.dart`.
/// `Helper.close` is used in dead code and live only in the excluded
/// `bin/main.dart`, which doesn't name `Helper`.
void main() {
  test(
    'a member of both variants used in dead code and live only in an excluded file is used in both',
    () async {
      const helper = '''
class Helper {
  void close() {}
}
''';
      final root = writeTempPackage('demo', {
        'lib/demo.dart': '''
import 'src/helper_io.dart' if (dart.library.js_interop) 'src/helper_web.dart';

void _dead() => Helper().close();
''',
        'lib/src/helper_io.dart': helper,
        'lib/src/helper_web.dart': helper,
        'bin/make.dart': '''
import 'package:demo/src/helper_io.dart'
    if (dart.library.js_interop) 'package:demo/src/helper_web.dart';

Helper make() => Helper();
''',
        'bin/main.dart': '''
import 'make.dart';

void main() => make().close();
''',
      });

      final result = await Ciach(
        .new(
          rootPath: root.path,
          exportedPackages: const ['**'],
          excludeGlobs: const ['bin/**'],
        ),
      ).run();

      check(
        result.unused.map((d) => (d.filePath, d.qualifiedName)),
      ).deepEquals([('lib/demo.dart', '_dead')]);
    },
  );
}
