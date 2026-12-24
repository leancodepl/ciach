/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/unused_parameters.dart';
import 'package:test/test.dart';

import '../support/temp_package.dart';

/// Runs the finder on a library in three files. `lib/kept.dart` declares the
/// private type `_Kept`, `lib/library.dart` names it, and `lib/caller.dart`
/// uses its members without naming it, so a lookup in the files that name
/// the type misses those uses.
void main() {
  /// Runs the finder on a library whose `_Kept` has [members], whose
  /// `lib/library.dart` holds [named], and in which `main` runs [calls].
  Future<FinderResult> scan({
    required String members,
    required String named,
    required String calls,
    List<String> exportedPackages = const [],
    List<String> excludeGlobs = const [],
    bool transitive = true,
    Set<SymbolKind> kinds = FinderOptions.defaultKinds,
  }) async {
    final root = writeTempPackage('private_types', {
      'lib/library.dart':
          '''
part 'caller.dart';
part 'kept.dart';

$named
''',
      'lib/kept.dart':
          '''
part of 'library.dart';

class _Kept {
$members
}
''',
      'lib/caller.dart':
          '''
part of 'library.dart';

void main() {
$calls
}
''',
    });
    return await Ciach(
      .new(
        rootPath: root.path,
        exportedPackages: exportedPackages,
        excludeGlobs: excludeGlobs,
        transitive: transitive,
        kinds: kinds,
      ),
    ).run();
  }

  group(
    'keeps a member whose only live use is in a file that does not name its private type',
    () {
      Future<Set<String>> unusedMembers({
        List<String> exportedPackages = const [],
        List<String> excludeGlobs = const [],
        bool transitive = true,
        Set<SymbolKind> kinds = FinderOptions.defaultKinds,
      }) async {
        final result = await scan(
          members: '''
  int get value => 1;
  void live() {}
  void usedByDead() {}
  void unused() {}
  static void staticUnused() {}
''',
          named: '''
_Kept _make() => _Kept();

void _dead() => _Kept()
  ..value
  ..live()
  ..usedByDead();
''',
          calls: '''
  _make().live();
  print(_make().value);
''',
          exportedPackages: exportedPackages,
          excludeGlobs: excludeGlobs,
          transitive: transitive,
          kinds: kinds,
        );
        // The lookup of the uses that the server's references miss isn't what
        // keeps the member.
        expect(result.recoveredReferences, isEmpty);
        return {for (final finding in result.unused) finding.qualifiedName};
      }

      const unused = {'_dead', '_Kept.unused', '_Kept.staticUnused'};

      test('by default', () async {
        expect(await unusedMembers(), {...unused, '_Kept.usedByDead'});
      });

      test('with `exported-packages`', () async {
        expect(await unusedMembers(exportedPackages: const ['**']), {
          ...unused,
          '_Kept.usedByDead',
        });
      });

      test('without `transitive`', () async {
        expect(await unusedMembers(transitive: false), unused);
      });

      test('when that file is excluded', () async {
        expect(await unusedMembers(excludeGlobs: const ['lib/caller.dart']), {
          ...unused,
          '_Kept.usedByDead',
        });
      });

      test('when `kinds` leaves the type out', () async {
        expect(await unusedMembers(kinds: const {.method}), {
          '_Kept.unused',
          '_Kept.staticUnused',
        });
      });
    },
  );

  test(
    'reports only the field that nothing reads, not one that is read where its private type is named or only in a file that does not name it',
    () async {
      final result = await scan(
        members: '''
  _Kept(this.readHere, this.readInCaller, this.neverRead);

  final int readHere;
  final int readInCaller;
  final int neverRead;
''',
        named: '''
_Kept _make() => _Kept(1, 2, 3);

void show(int value) => print(_Kept(value, 2, 3).readHere);
''',
        calls: '''
  show(4);
  print(_make().readInCaller);
''',
      );

      expect(
        {
          for (final finding in result.unused)
            (finding.qualifiedName, finding.hint),
        },
        {('_Kept.neverRead', NeverReadFields.hint)},
      );
    },
  );

  test(
    'reports only the parameter that no call passes, not one that is passed only in a file that does not name its private type',
    () async {
      final result = await scan(
        members: '''
  void run({int passed = 1, int neverPassed = 2}) =>
      print(passed + neverPassed);
''',
        named: '''
_Kept _make() => _Kept();

void show() => _Kept().run();
''',
        calls: '''
  show();
  _make().run(passed: 3);
''',
      );

      expect(
        {for (final finding in result.unused) (finding.name, finding.hint)},
        {('neverPassed', UnusedParameters.unsuppliedHint)},
      );
    },
  );

  test('lists every dead caller of an unused member', () async {
    final result = await scan(
      members: '  void run() {}',
      named: '''
void _firstDead() => _Kept().run();

void _secondDead() => _Kept().run();

void show() => print(_Kept());
''',
      calls: '  show();',
    );

    final member = result.unused.singleWhere((d) => d.name == 'run');
    expect(member.onlyReferencedFrom.map((d) => d.qualifiedName), [
      '_firstDead',
      '_secondDead',
    ]);
  });
}
