/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:test/scaffolding.dart';

import '../support/temp_package.dart';

/// Checks which members of a private type `_Kept`, which has an unused
/// instance method and an unused static method, `--no-public` and
/// `exported-packages` report, and that both report the same ones.
void main() {
  /// Returns the names that a scan reports in a package whose `lib/ops.dart`
  /// holds [library] and that holds [files] by path, by the option that the
  /// scan uses: `--no-public` or `exported-packages: ['**']`.
  Future<Map<String, Set<String>>> findUnused(
    String library, {
    Map<String, String> files = const {},
  }) async {
    final root = writeTempPackage('ops', {
      'lib/ops.dart':
          '''
$library

class _Kept {
  void instanceDead() {}
  static void staticDead() {}
}
''',
      ...files,
    });
    Future<Set<String>> scan({
      required bool includePublic,
      required List<String> exportedPackages,
    }) async {
      final result = await Ciach(
        .new(
          rootPath: root.path,
          includePublic: includePublic,
          exportedPackages: exportedPackages,
          // Lists each dead member. With transitive reporting, a type whose
          // only users are dead would be reported instead of its members.
          transitive: false,
        ),
      ).run();
      return result.unused.map((d) => d.qualifiedName).toSet();
    }

    return {
      '--no-public': await scan(
        includePublic: false,
        exportedPackages: const [],
      ),
      'exported-packages': await scan(
        includePublic: true,
        exportedPackages: const ['**'],
      ),
    };
  }

  const both = {'_Kept.instanceDead', '_Kept.staticDead'};
  const staticOnly = {'_Kept.staticDead'};

  test(
    'with either option, reports the instance members of a private type that only the `on` type of a public extension names',
    () async {
      check(
        await findUnused('extension Doubling on _Kept {}'),
      ).deepEquals({'--no-public': both, 'exported-packages': both});
    },
  );

  test(
    'with either option, reports the instance members of a private type that only a private function returns',
    () async {
      check(
        await findUnused('''
_Kept _make() => _Kept();

void use() => print(_make());
'''),
      ).deepEquals({'--no-public': both, 'exported-packages': both});
    },
  );

  test(
    'with either option, keeps the instance members of a private type that a public function without a return type returns',
    () async {
      check(await findUnused('make() => _Kept();')).deepEquals({
        '--no-public': staticOnly,
        'exported-packages': staticOnly,
      });
    },
  );

  test(
    'with either option, keeps the instance members of a private type that a public function returns through a type parameter',
    () async {
      check(await findUnused('T make<T>() => _Kept() as T;')).deepEquals({
        '--no-public': staticOnly,
        'exported-packages': staticOnly,
      });
    },
  );

  test(
    'with `exported-packages`, reports the members of a private type that only an unexported library exposes, also when an exported library exposes a type of the same name',
    () async {
      final unused = await findUnused(
        '_Kept make() => _Kept();',
        files: {
          'lib/src/unexported.dart': '''
class _Kept {
  void unexportedDead() {}
}

_Kept makeUnexported() => _Kept();
''',
        },
      );
      check(unused['exported-packages']).isNotNull().deepEquals({
        ...staticOnly,
        'makeUnexported',
        '_Kept.unexportedDead',
      });
    },
  );
}
