/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  for (final (where, analysisRoot) in [
    ('', null),
    (' within the analysis root', 'root'),
  ]) {
    test(
      'the code of a package that another package uses is still used after the package moves$where',
      () async {
        // `helper`, outside the scanned directory, uses all of `core`.
        final tmp = createTempDir()
          ..write('root/first/pubspec.yaml', '''
name: core
environment:
  sdk: ^3.10.0
dev_dependencies:
  helper:
    path: ../../helper
''')
          ..write(
            'root/first/.dart_tool/package_config.json',
            packageConfig({'core': '.', 'helper': '../../helper'}),
          )
          ..write('root/first/lib/core.dart', '''
class Greeter {
  String greet() => 'hi';
}

String shout(String text) => text.toUpperCase();
''')
          ..write('helper/pubspec.yaml', '''
name: helper
environment:
  sdk: ^3.10.0
dependencies:
  core: any
''')
          ..write('helper/lib/helper.dart', '''
import 'package:core/core.dart';

void help() => print(shout(Greeter().greet()));
''');
        String pathOf(String path) => p.join(tmp.path, path);
        Future<Iterable<String>> unusedIn(String package) async {
          final result = await Ciach(
            .new(
              rootPath: pathOf(package),
              analysisRootPath: analysisRoot?.let(pathOf),
            ),
          ).run();
          return result.unused.map((d) => d.qualifiedName);
        }

        check(await unusedIn('root/first')).isEmpty;
        Directory(pathOf('root/first')).renameSync(pathOf('root/second'));
        check(await unusedIn('root/second')).isEmpty;
      },
    );
  }
}
