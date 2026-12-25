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

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  test(
    'an annotation on a statement that declares several variables applies to each of them',
    () async {
      final root = createTempDir();
      void write(String path, String contents) => root.write(path, contents);
      write('.dart_tool/package_config.json', packageConfig({'vars': '.'}));
      write('pubspec.yaml', '''
name: vars
environment: {sdk: ^3.13.0}
''');
      write('lib/vars.dart', '''
@pragma('vm:entry-point')
int first = 0, second = 0;

int reported = 0, alsoReported = 0;

class Holder {
  @pragma('vm:entry-point')
  static int firstField = 0, secondField = 0;
}

void main() => print(Holder());
''');

      final result = await Ciach(.new(rootPath: root.path)).run();

      check(
        result.unused.map((d) => d.qualifiedName),
      ).unorderedEquals({'reported', 'alsoReported'});
    },
  );
}
