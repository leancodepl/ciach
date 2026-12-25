/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/project_config/pigeon.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

void main() {
  /// Returns the rules, as text, for a package with the Dart files [files],
  /// by their paths in the package, that depends on [dependencies].
  List<String> rules(
    Map<String, String> files, {
    Set<String> dependencies = const {'pigeon'},
  }) {
    final package = createTempDir();
    files.forEach(package.write);
    return [
      for (final rule in pigeonEntryPoints(
        package.path,
        (name: 'app', dependencies: dependencies, yaml: null),
        [for (final path in files.keys) p.join(package.path, path)],
      ))
        '$rule',
    ];
  }

  test(
    'finds the input files: the Dart files that import `package:pigeon/pigeon.dart`',
    () {
      const files = {
        'pigeons/messages.dart': '''
import 'package:pigeon/pigeon.dart';

@HostApi()
abstract class MessageApi {}
''',
        'pigeons/events.dart': '''
import "package:pigeon/pigeon.dart" as pigeon;
''',
        'lib/app.dart': '''
// import 'package:pigeon/pigeon.dart';
const uri = 'package:pigeon/pigeon.dart';
''',
        'lib/other.dart': "import 'package:pigeon/other.dart';",
      };

      check(rules(files)).deepEquals([
        'declarations that Pigeon reads in pigeons/events.dart or pigeons/messages.dart',
      ]);
    },
  );

  test('a package without a Pigeon input file has no rule', () {
    check(rules(const {'lib/app.dart': 'class App {}'})).isEmpty;
  });

  test('a package that does not depend on `pigeon` has no rule', () {
    check(
      rules(
        const {'pigeons/messages.dart': "import 'package:pigeon/pigeon.dart';"},
        dependencies: {'meta'},
      ),
    ).isEmpty;
  });
}
