import 'package:checks/checks.dart';
import 'package:ciach/src/cli/log_format.dart';
import 'package:ciach/src/util/log.dart';
import 'package:test/scaffolding.dart';

void main() {
  const plain = LogFormatter();
  const verbose = LogFormatter(verbose: true);
  const styled = LogFormatter(style: .new(enabled: true));
  const elapsed = Duration(milliseconds: 1234);

  LogRecord record(
    Level level,
    String message, {
    String logger = 'ciach.finder',
    Object? error,
    StackTrace stackTrace = .empty,
  }) => .new(level, message, logger, error, stackTrace);

  /// Returns what [formatter] makes of the message `text` at each of [levels].
  Map<Level, String> lines(LogFormatter formatter, Iterable<Level> levels) => {
    for (final level in levels)
      level: formatter.line(record(level, 'text'), elapsed),
  };

  test(
    'labels errors and warnings, and leaves the other levels as they are',
    () {
      final expected = {
        Level.SEVERE: 'error: text\n',
        Level.WARNING: 'warning: text\n',
        Level.INFO: 'text\n',
        Level.CONFIG: 'text\n',
        Level.FINEST: 'text\n',
      };

      check(lines(plain, expected.keys)).deepEquals(expected);
    },
  );

  test('colors each level', () {
    final expected = {
      Level.SEVERE: '\x1b[1m\x1b[31merror:\x1b[39m\x1b[22m text\n',
      Level.WARNING: '\x1b[1m\x1b[33mwarning:\x1b[39m\x1b[22m text\n',
      Level.INFO: 'text\n',
      Level.CONFIG: '\x1b[35mtext\x1b[39m\n',
      Level.FINE: '\x1b[2mtext\x1b[22m\n',
      Level.FINER: '\x1b[2mtext\x1b[22m\n',
    };

    check(lines(styled, expected.keys)).deepEquals(expected);
  });

  test('a severe record carrying an error says all there is about it', () {
    check(
        plain.line(
          record(.SEVERE, 'ciach stopped.', error: RangeError('Index')),
          elapsed,
        ),
      )
      ..startsWith('error: Internal error: RangeError')
      ..contains('This is a bug in ciach')
      ..endsWith('Run with -v for the stack trace.\n');
  });

  test('verbose stamps the time and names the logger', () {
    const expected = {
      'ciach.finder': '[  1.2s] [finder]  Opening\n',
      'ciach.lsp': '[  1.2s] [lsp]     Opening\n',
      'other': '[  1.2s] [other]   Opening\n',
    };

    check({
      for (final logger in expected.keys)
        logger: verbose.line(record(.INFO, 'Opening', logger: logger), elapsed),
    }).deepEquals(expected);
  });

  test('verbose stamps the time in seconds', () {
    check(
      verbose.line(record(.INFO, 'Done'), const .new(seconds: 100)),
    ).equals('[100.0s] [finder]  Done\n');
  });

  test('verbose shows the stack trace of a severe record', () {
    check(
      verbose.line(
        record(
          .SEVERE,
          'ciach stopped.',
          error: RangeError('Index'),
          stackTrace: .fromString('#0      main (file:///x.dart:1:1)'),
        ),
        elapsed,
      ),
    ).contains('#0      main (file:///x.dart:1:1)');
  });

  test('verbose lines up continuation lines under the message', () {
    check(
      verbose.line(
        record(.WARNING, '''
first

second'''),
        elapsed,
      ),
    ).equals('''
[  1.2s] [finder]  warning: first

                   second
''');
  });

  test('the progress line is dim', () {
    check(styled.progress('Opening')).equals('\x1b[2mOpening\x1b[22m');
  });
}
