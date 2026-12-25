import 'package:checks/checks.dart';
import 'package:ciach/src/cli/log_format.dart';
import 'package:ciach/src/util/log.dart';
import 'package:test/scaffolding.dart';

void main() {
  const plain = LogFormatter();
  const styled = LogFormatter(style: .new(enabled: true));
  const elapsed = Duration(milliseconds: 1234);

  LogRecord record(
    Level level,
    String message, {
    String logger = 'ciach.finder',
    Object? error,
    StackTrace stackTrace = .empty,
  }) => .new(level, message, logger, error, stackTrace);

  String line(LogFormatter f, Level level, String message) =>
      f.line(record(level, message), elapsed);

  test('labels errors and warnings; leaves the rest as said', () {
    check(line(plain, .SEVERE, 'broken')).equals('error: broken\n');
    check(line(plain, .WARNING, 'odd')).equals('warning: odd\n');
    check(line(plain, .INFO, 'Opening')).equals('Opening\n');
    check(line(plain, .CONFIG, 'color: auto')).equals('color: auto\n');
    check(line(plain, .FINEST, 'deep')).equals('deep\n');
  });

  test('colors each level', () {
    check(
      line(styled, .SEVERE, 'broken'),
    ).equals('\x1b[1m\x1b[31merror:\x1b[39m\x1b[22m broken\n');
    check(
      line(styled, .WARNING, 'odd'),
    ).equals('\x1b[1m\x1b[33mwarning:\x1b[39m\x1b[22m odd\n');
    check(line(styled, .INFO, 'Opening')).equals('Opening\n');
    check(line(styled, .CONFIG, 'x')).equals('\x1b[35mx\x1b[39m\n');
    check(line(styled, .FINE, 'x')).equals('\x1b[2mx\x1b[22m\n');
    check(line(styled, .FINER, 'x')).equals('\x1b[2mx\x1b[22m\n');
  });

  test('a severe record carrying an error says all there is about it', () {
    final text = plain.line(
      record(.SEVERE, 'ciach stopped.', error: RangeError('Index')),
      elapsed,
    );
    check(text)
      ..startsWith('error: Internal error: RangeError')
      ..contains('This is a bug in ciach')
      ..endsWith('Run with -v for the stack trace.\n');
  });

  test('verbose stamps the time and names the area talking', () {
    const verbose = LogFormatter(verbose: true);
    check(
      verbose.line(record(.INFO, 'Opening'), elapsed),
    ).equals('[  1.2s] [finder]  Opening\n');
    check(
      verbose.line(record(.FINE, 'Started', logger: 'ciach.lsp'), elapsed),
    ).equals('[  1.2s] [lsp]     Started\n');
    check(
      verbose.line(record(.INFO, 'x', logger: 'other'), elapsed),
    ).equals('[  1.2s] [other]   x\n');
  });

  test('verbose stamps the time in seconds', () {
    check(
      const LogFormatter(
        verbose: true,
      ).line(record(.INFO, 'Done'), const .new(seconds: 100)),
    ).equals('[100.0s] [finder]  Done\n');
  });

  test('verbose shows the stack trace of a severe record', () {
    final text = const LogFormatter(verbose: true).line(
      record(
        .SEVERE,
        'ciach stopped.',
        error: RangeError('Index'),
        stackTrace: .fromString('#0      main (file:///x.dart:1:1)'),
      ),
      elapsed,
    );
    check(text).contains('#0      main (file:///x.dart:1:1)');
  });

  test('verbose lines up continuation lines under the message', () {
    const verbose = LogFormatter(verbose: true);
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
