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
  late Directory tmp;

  // `helper`, outside the scanned directory, uses all of `core`.
  setUp(() {
    tmp = createTempDir();
    for (final MapEntry(key: path, value: contents) in {
      'root/first/pubspec.yaml': '''
name: core
environment:
  sdk: ^3.10.0
dev_dependencies:
  helper:
    path: ../../helper
''',
      'root/first/.dart_tool/package_config.json': packageConfig({
        'core': '.',
        'helper': '../../helper',
      }),
      'root/first/lib/core.dart': '''
class Greeter {
  String greet() => 'hi';
}

String shout(String text) => text.toUpperCase();
''',
      'helper/pubspec.yaml': '''
name: helper
environment:
  sdk: ^3.10.0
dependencies:
  core: any
''',
      'helper/lib/helper.dart': '''
import 'package:core/core.dart';

void help() => print(shout(Greeter().greet()));
''',
    }.entries) {
      tmp.write(path, contents);
    }
  });

  Future<List<String>> unusedIn(String package, {String? analysisRoot}) async {
    final result = await Ciach(
      .new(
        rootPath: p.join(tmp.path, package),
        analysisRootPath: analysisRoot?.let((root) => p.join(tmp.path, root)),
      ),
    ).run();
    return [for (final d in result.unused) d.qualifiedName];
  }

  void move(String from, String to) =>
      Directory(p.join(tmp.path, from)).renameSync(p.join(tmp.path, to));

  test(
    'the code of a package that another package uses is still used after the package moves',
    () async {
      check(await unusedIn('root/first')).isEmpty;
      move('root/first', 'root/second');
      check(await unusedIn('root/second')).isEmpty;
    },
  );

  test(
    'the code of a package that another package uses is still used after the package moves within the analysis root',
    () async {
      check(await unusedIn('root/first', analysisRoot: 'root')).isEmpty;
      move('root/first', 'root/second');
      check(await unusedIn('root/second', analysisRoot: 'root')).isEmpty;
    },
  );
}
