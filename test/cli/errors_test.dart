import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/errors.dart';
import 'package:test/test.dart';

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
    expect(text, '''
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
    expect(
      text,
      'error: The Dart analysis server did not answer `textDocument/references` within 1 minute. Run ciach again, and do not change the code while it runs.\n',
    );
  });

  test('a restarted analysis says what caused it and what to do', () {
    final text = describeFatalError(
      const AnalysisRestartedException(),
      stack,
      verbose: false,
    );
    expect(
      text,
      'error: The Dart analysis server restarted its analysis during the scan, because a file such as `pubspec.yaml` or `package_config.json` changed. Run ciach again, and do not change the code while it runs.\n',
    );
  });

  test('a failed request points at -v for the server stack', () {
    const error = LspRequestException(
      'initialize',
      'Bad state',
      detail: '#0      Server.init',
    );
    expect(describeFatalError(error, stack, verbose: false), '''
error: The Dart analysis server failed initialize: Bad state.
Likely a Dart SDK bug; -v shows the stack trace.
''');
    expect(
      describeFatalError(error, stack, verbose: true),
      allOf(
        contains('Server stack trace:\n#0      Server.init'),
        endsWith('#0      main (file:///x.dart:1:1)\n'),
      ),
    );
  });

  test('a failed removal names the files it already rewrote', () {
    expect(
      describeFatalError(
        const RemovalException(
          filePath: 'lib/b.dart',
          cause: 'Permission denied',
          changedFiles: ['lib/a.dart'],
        ),
        stack,
        verbose: false,
      ),
      'error: Could not remove declarations from lib/b.dart: Permission denied. Already rewritten: lib/a.dart.\n',
    );
  });

  test('an unresolved package error lists the packages and the fix', () {
    expect(
      describeFatalError(
        const UnresolvedPackagesException(['.', 'packages/ds']),
        stack,
        verbose: false,
      ),
      '''
error: Run `dart pub get` (or `flutter pub get`) in these packages first:
  .
  packages/ds
Without it, ciach would report code they use as unused.
''',
    );
    expect(
      describeFatalError(
        const UnresolvedPackagesException(['packages/ds']),
        stack,
        verbose: false,
      ),
      '''
error: Run `dart pub get` (or `flutter pub get`) in this package first:
  packages/ds
Without it, ciach would report code it uses as unused.
To skip it instead, use `--exclude`.
''',
    );
    expect(
      describeFatalError(
        const UnresolvedPackagesException(['../..']),
        stack,
        verbose: false,
      ),
      '''
error: Run `dart pub get` (or `flutter pub get`) in this package first:
  ../..
Without it, ciach would report code it uses as unused.
''',
    );
  });

  test('-v adds no stack trace to an error the user can fix', () {
    expect(
      describeFatalError(
        const UnresolvedPackagesException(['packages/ds']),
        stack,
        verbose: true,
      ),
      isNot(contains('#0')),
    );
  });

  test('a file system error reads as one line', () {
    expect(
      describeFatalError(
        const FileSystemException(
          'Cannot open file',
          'lib/a.dart',
          .new('No such file or directory', 2),
        ),
        stack,
        verbose: false,
      ),
      'error: Cannot open file: lib/a.dart: No such file or directory\n',
    );
  });

  test(
    'a program that could not start is described in one line, without asking for a bug report',
    () {
      expect(
        describeFatalError(
          const ProcessException('dart', [
            'language-server',
          ], 'No such file or directory'),
          stack,
          verbose: false,
        ),
        'error: Could not start `dart`: No such file or directory\n',
      );
    },
  );

  test('anything else is a ciach bug: asks for a report', () {
    final text = describeFatalError(
      RangeError('Index out of range'),
      stack,
      verbose: false,
    );
    expect(text, startsWith('error: Internal error: RangeError'));
    expect(text, contains('This is a bug in ciach'));
    expect(text, contains('https://github.com/leancodepl/ciach/issues'));
    expect(text, endsWith('Run with -v for the stack trace.\n'));
    expect(text, isNot(contains('#0')));

    expect(
      describeFatalError(RangeError('x'), stack, verbose: true),
      allOf(contains('#0      main'), isNot(contains('Run with -v'))),
    );
  });
}
