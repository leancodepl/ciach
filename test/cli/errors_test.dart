import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/errors.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';

void main() {
  final stack = StackTrace.fromString('#0      main (file:///x.dart:1:1)');

  String describe(Object error, {bool verbose = false}) =>
      describeFatalError(error, stack, verbose: verbose);

  test('a server that died says so, without a stack trace', () {
    check(
      describe(
        const AnalysisServerExitedException(
          executable: 'dart',
          exitCode: 255,
          stderr: 'Out of memory',
        ),
      ),
    ).equals('''
error: The Dart analysis server (`dart language-server`) exited unexpectedly with code 255.
Its stderr:
Out of memory
''');
  });

  test('a request without an answer says how long ciach waited', () {
    check(
      describe(
        const UnansweredRequestException(
          'textDocument/references',
          .new(minutes: 1),
        ),
      ),
    ).equals(
      'error: The Dart analysis server did not answer `textDocument/references` within 1 minute. Run ciach again, and do not change the code while it runs.\n',
    );
  });

  test('a restarted analysis says what caused it and what to do', () {
    check(describe(const AnalysisRestartedException())).equals(
      'error: The Dart analysis server restarted its analysis during the scan, because a file such as `pubspec.yaml` or `package_config.json` changed. Run ciach again, and do not change the code while it runs.\n',
    );
  });

  test('a failed request points at -v for the server stack', () {
    const error = LspRequestException(
      'initialize',
      'Bad state',
      detail: '#0      Server.init',
    );
    check(describe(error)).equals('''
error: The Dart analysis server failed initialize: Bad state.
Likely a Dart SDK bug; -v shows the stack trace.
''');
    check(describe(error, verbose: true))
      ..contains('Server stack trace:\n#0      Server.init')
      ..endsWith('#0      main (file:///x.dart:1:1)\n');
  });

  test('a failed removal names the files it already rewrote', () {
    check(
      describe(
        const RemovalException(
          filePath: 'lib/b.dart',
          cause: 'Permission denied',
          changedFiles: ['lib/a.dart'],
        ),
      ),
    ).equals(
      'error: Could not remove declarations from lib/b.dart: Permission denied. Already rewritten: lib/a.dart.\n',
    );
  });

  test('an unresolved package error lists the packages and the fix', () {
    check(
      describe(const UnresolvedPackagesException(['.', 'packages/ds'])),
    ).equals('''
error: Run `dart pub get` (or `flutter pub get`) in these packages first:
  .
  packages/ds
Without it, ciach would report code they use as unused.
''');
    check(describe(const UnresolvedPackagesException(['packages/ds']))).equals(
      '''
error: Run `dart pub get` (or `flutter pub get`) in this package first:
  packages/ds
Without it, ciach would report code it uses as unused.
To skip it instead, use `--exclude`.
''',
    );
    check(describe(const UnresolvedPackagesException(['../..']))).equals('''
error: Run `dart pub get` (or `flutter pub get`) in this package first:
  ../..
Without it, ciach would report code it uses as unused.
''');
  });

  test('-v adds no stack trace to an error the user can fix', () {
    check(
      describe(
        const UnresolvedPackagesException(['packages/ds']),
        verbose: true,
      ),
    ).doesNotContain('#0');
  });

  test('a file system error reads as one line', () {
    check(
      describe(
        const FileSystemException(
          'Cannot open file',
          'lib/a.dart',
          .new('No such file or directory', 2),
        ),
      ),
    ).equals(
      'error: Cannot open file: lib/a.dart: No such file or directory\n',
    );
  });

  test(
    'a program that could not start is described in one line, without asking for a bug report',
    () {
      check(
        describe(
          const ProcessException('dart', [
            'language-server',
          ], 'No such file or directory'),
        ),
      ).equals('error: Could not start `dart`: No such file or directory\n');
    },
  );

  test('anything else is a ciach bug: asks for a report', () {
    check(describe(RangeError('Index out of range')))
      ..startsWith('error: Internal error: RangeError')
      ..contains('This is a bug in ciach')
      ..contains('https://github.com/leancodepl/ciach/issues')
      ..endsWith('Run with -v for the stack trace.\n')
      ..doesNotContain('#0');

    check(describe(RangeError('x'), verbose: true))
      ..contains('#0      main')
      ..doesNotContain('Run with -v');
  });
}
