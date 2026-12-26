/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/unused_parameters.dart';
import 'package:test/scaffolding.dart';

import '../support/ciach_kernel.dart';
import '../support/temp_package.dart';

/// Runs the finder on a library in three files. `lib/kept.dart` declares the
/// private type `_Kept`, `lib/library.dart` names it, and `lib/caller.dart`
/// uses its members without naming it, so a lookup in the files that name
/// the type misses those uses.
void main() {
  /// Writes a library whose `_Kept` has [members], whose `lib/library.dart`
  /// holds [named], and in which `main` runs [calls]. Returns the path of its
  /// package.
  String writeLibrary({
    required String members,
    required String named,
    required String calls,
  }) => writeTempPackage('private_types', {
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
  }).path;

  /// Scans the library that [writeLibrary] writes, and returns its findings
  /// with their hints.
  Future<Set<({String name, String? hint})>> scan({
    required String members,
    required String named,
    required String calls,
  }) async {
    final result = await Ciach(
      .new(
        rootPath: writeLibrary(members: members, named: named, calls: calls),
      ),
    ).run();
    return {
      for (final finding in result.unused)
        (name: finding.qualifiedName, hint: finding.hint),
    };
  }

  group(
    'keeps a member whose only live use is in a file that does not name its private type',
    () {
      Future<Set<String>> unusedWith({
        List<String> exportedPackages = const [],
        List<String> excludeGlobs = const [],
        bool transitive = true,
        Set<SymbolKind> kinds = FinderOptions.defaultKinds,
      }) async {
        final result = await Ciach(
          .new(
            rootPath: writeLibrary(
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
            ),
            exportedPackages: exportedPackages,
            excludeGlobs: excludeGlobs,
            transitive: transitive,
            kinds: kinds,
          ),
        ).run();
        // The lookup of the uses that the server's references miss isn't what
        // keeps the member.
        check(result.recoveredReferences).isEmpty;
        return {for (final finding in result.unused) finding.qualifiedName};
      }

      const unused = {'_dead', '_Kept.unused', '_Kept.staticUnused'};

      test('by default', () async {
        check(await unusedWith()).deepEquals({...unused, '_Kept.usedByDead'});
      });

      test('with `exported-packages`', () async {
        check(
          await unusedWith(exportedPackages: const ['**']),
        ).deepEquals({...unused, '_Kept.usedByDead'});
      });

      test('without `transitive`', () async {
        check(await unusedWith(transitive: false)).deepEquals(unused);
      });

      test('when that file is excluded', () async {
        check(
          await unusedWith(excludeGlobs: const ['lib/caller.dart']),
        ).deepEquals({...unused, '_Kept.usedByDead'});
      });

      test('when `kinds` leaves the type out', () async {
        check(
          await unusedWith(kinds: const {.method}),
        ).deepEquals({'_Kept.unused', '_Kept.staticUnused'});
      });
    },
  );

  test(
    'reports only the field that nothing reads, not one that is read where its private type is named or only in a file that does not name it',
    () async {
      check(
        await scan(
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
        ),
      ).deepEquals({(name: '_Kept.neverRead', hint: NeverReadFields.hint)});
    },
  );

  test('reports a field that is only set and copied by `copyWith`', () async {
    check(
      await scan(
        members: '''
  _Kept({required this.copied, required this.read});

  final int copied;
  final int read;

  _Kept copyWith({int? read}) =>
      _Kept(copied: copied, read: read ?? this.read);
''',
        named: '''
void show() => print(_Kept(copied: 1, read: 2).copyWith(read: 3).read);
''',
        calls: '  show();',
      ),
    ).deepEquals({(name: '_Kept.copied', hint: NeverReadFields.hint)});
  });

  test(
    'finishes when the alternatives of a pattern declare a variable with the name of a field',
    () async {
      final rootPath = writeLibrary(
        members: '''
  _Kept(this.value);

  final int value;
''',
        named: '''
class _Other {
  _Other(this.value);

  final int value;
}

void show(Object object) {
  if (object case _Kept(:final value) || _Other(:final value)) {
    print(value);
  }
}
''',
        calls: '''
  show(_Kept(1));
  show(_Other(2));
''',
      );

      // A scan that never ends blocks its isolate, and a timeout in that
      // isolate never fires. A separate process can be killed.
      final process = await Process.start(Platform.resolvedExecutable, [
        await compileCiachKernel(),
        rootPath,
        '--set-exit-if-changed',
      ]);
      final output = Future.wait([
        process.stdout.transform(systemEncoding.decoder).join(),
        process.stderr.transform(systemEncoding.decoder).join(),
      ]);
      const limit = Duration(seconds: 60);
      final exitCode = await process.exitCode.timeout(
        limit,
        onTimeout: () {
          process.kill(.sigkill);
          throw TimeoutException('The scan did not end', limit);
        },
      );

      check(exitCode, because: (await output).join('\n')).equals(0);
    },
  );

  test(
    'reports only the parameter that no call passes, not one that is passed only in a file that does not name its private type',
    () async {
      check(
        await scan(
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
        ),
      ).deepEquals({
        (name: '_Kept.run.neverPassed', hint: UnusedParameters.unsuppliedHint),
      });
    },
  );

  test('lists every dead caller of an unused member', () async {
    final result = await Ciach(
      .new(
        rootPath: writeLibrary(
          members: '  void run() {}',
          named: '''
void _firstDead() => _Kept().run();

void _secondDead() => _Kept().run();

void show() => print(_Kept());
''',
          calls: '  show();',
        ),
      ),
    ).run();

    final member = result.unused.singleWhere((d) => d.name == 'run');
    check(
      member.onlyReferencedFrom.map((d) => d.qualifiedName),
    ).deepEquals(['_firstDead', '_secondDead']);
  });
}
