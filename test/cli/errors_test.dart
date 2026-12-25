import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/errors.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';

void main() {
  final stack = StackTrace.fromString('#0      main (file:///x.dart:1:1)');

  test('a server that died says so, without a stack trace', () {
    final text = describeFatalError(
      const AnalysisServerExitedException(
        executable: 'dart',
        exitCode: 255,
        stderr: 'Out of memory',
      ),
      stack,
      verbose: false,
    );
    check(text).equals('''
error: The Dart analysis server (`dart language-server`) exited unexpectedly with code 255.
Its stderr:
Out of memory
''');
  });

  test('a request without an answer says how long ciach waited', () {
    final text = describeFatalError(
      const UnansweredRequestException(
        'textDocument/references',
        .new(minutes: 1),
      ),
      stack,
      verbose: false,
    );
    check(text).equals(
      'error: The Dart analysis server did not answer `textDocument/references` within 1 minute. Run ciach again, and do not change the code while it runs.\n',
    );
  });

  test('a failed request points at -v for the server stack', () {
    const error = LspRequestException(
      'initialize',
      'Bad state',
      detail: '#0      Server.init',
    );
    check(describeFatalError(error, stack, verbose: false)).equals('''
error: The Dart analysis server failed initialize: Bad state.
Likely a Dart SDK bug; -v shows the stack trace.
''');
    check(describeFatalError(error, stack, verbose: true))
      ..contains('Server stack trace:\n#0      Server.init')
      ..endsWith('#0      main (file:///x.dart:1:1)\n');
  });

  test('a failed removal names the files it already rewrote', () {
    check(
      describeFatalError(
        const RemovalException(
          filePath: 'lib/b.dart',
          cause: 'Permission denied',
          changedFiles: ['lib/a.dart'],
        ),
        stack,
        verbose: false,
      ),
    ).equals(
      'error: Could not remove declarations from lib/b.dart: Permission denied. Already rewritten: lib/a.dart.\n',
    );
  });

  test('an unresolved package error lists the packages and the fix', () {
    check(
      describeFatalError(
        const UnresolvedPackagesException(['.', 'packages/ds']),
        stack,
        verbose: false,
      ),
    ).equals('''
error: Run `dart pub get` (or `flutter pub get`) in these packages first:
  .
  packages/ds
Without it, ciach would report code they use as unused.
''');
    check(
      describeFatalError(
        const UnresolvedPackagesException(['packages/ds']),
        stack,
        verbose: false,
      ),
    ).equals('''
error: Run `dart pub get` (or `flutter pub get`) in this package first:
  packages/ds
Without it, ciach would report code it uses as unused.
To skip it instead, use `--exclude`.
''');
    check(
      describeFatalError(
        const UnresolvedPackagesException(['../..']),
        stack,
        verbose: false,
      ),
    ).equals('''
error: Run `dart pub get` (or `flutter pub get`) in this package first:
  ../..
Without it, ciach would report code it uses as unused.
''');
  });

  test('-v adds no stack trace to an error the user can fix', () {
    check(
      describeFatalError(
        const UnresolvedPackagesException(['packages/ds']),
        stack,
        verbose: true,
      ),
    ).doesNotContain('#0');
  });

  test('a file system error reads as one line', () {
    check(
      describeFatalError(
        const FileSystemException(
          'Cannot open file',
          'lib/a.dart',
          .new('No such file or directory', 2),
        ),
        stack,
        verbose: false,
      ),
    ).equals(
      'error: Cannot open file: lib/a.dart: No such file or directory\n',
    );
  });

  test(
    'a program that could not start is described in one line, without asking for a bug report',
    () {
      check(
        describeFatalError(
          const ProcessException('dart', [
            'language-server',
          ], 'No such file or directory'),
          stack,
          verbose: false,
        ),
      ).equals('error: Could not start `dart`: No such file or directory\n');
    },
  );

  test('anything else is a ciach bug: asks for a report', () {
    final text = describeFatalError(
      RangeError('Index out of range'),
      stack,
      verbose: false,
    );
    check(text)
      ..startsWith('error: Internal error: RangeError')
      ..contains('This is a bug in ciach')
      ..contains('https://github.com/leancodepl/ciach/issues')
      ..endsWith('Run with -v for the stack trace.\n')
      ..doesNotContain('#0');

    check(describeFatalError(RangeError('x'), stack, verbose: true))
      ..contains('#0      main')
      ..doesNotContain('Run with -v');
  });
}
