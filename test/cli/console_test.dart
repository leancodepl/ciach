import 'package:checks/checks.dart';
import 'package:ciach/src/cli/console.dart';
import 'package:ciach/src/util/log.dart';
import 'package:test/scaffolding.dart';

void main() {
  late StringBuffer out;
  late StringBuffer err;

  setUp(() {
    out = .new();
    err = .new();
    final rootLevel = Logger.root.level;
    addTearDown(() => Logger.root.level = rootLevel);
  });

  Console console({
    bool ansi = false,
    int? width,
    List<String> answers = const [],
  }) {
    final pending = [...answers];
    return .new(
      out: out,
      err: err,
      outSupportsAnsi: ansi,
      errSupportsAnsi: ansi,
      width: width,
      interactive: true,
      readLine: () => pending.isEmpty ? null : pending.removeAt(0),
    );
  }

  LogRecord record(String message, [Level level = .INFO]) =>
      .new(level, message, 'ciach.finder');

  test('the result goes to stdout, the log to stderr', () {
    console()
      ..output('findings')
      ..log(record('broken', .SEVERE))
      ..log(record('odd', .WARNING));
    check((
      '$out',
      '$err',
    )).equals(('findings\n', 'error: broken\nwarning: odd\n'));
  });

  test('shows warnings and errors only, until configured otherwise', () {
    final c = console()
      ..log(record('Opening'))
      ..log(record('detail', .FINE));
    check((
      '$err',
      c.level,
      Logger.root.level,
    )).equals(('', .WARNING, .WARNING));
  });

  test('configure sets the level the root logs at', () {
    final c = console()..configure(progress: true);
    check((c.level, Logger.root.level)).equals((.INFO, .INFO));
    c.configure(verbose: true);
    check((c.level, Logger.root.level)).equals((.ALL, .ALL));
  });

  test('styles each stream as configured', () {
    final c = console(ansi: true);
    check(c.outStyle.enabled).isTrue;
    c.configure(color: false);
    check((c.outStyle.enabled, c.errStyle.enabled)).equals((false, false));
  });

  test('a console built with no options has plain styles and no terminal', () {
    final c = Console(out: out, err: err);
    check((
      c.outStyle.enabled,
      c.errStyle.enabled,
      c.interactive,
      c.errIsTerminal,
    )).equals((false, false, false, false));
  });

  test('attach sets the level the root logs at', () {
    final c = console()..configure(progress: true);
    Logger.root.level = .OFF;
    final subscription = c.attach();
    addTearDown(subscription.cancel);
    check(Logger.root.level).equals(.INFO);
  });

  test('attach routes every record the root lets through', () async {
    final c = console()..configure(verbose: true);
    final subscription = c.attach();
    addTearDown(subscription.cancel);
    Logger('ciach.lsp').finest('deep');
    await pumpEventQueue();
    check('$err').contains('deep');
  });

  group('progress', () {
    test('overwrites one line, and clears it before anything else', () {
      const first = 'Checking references for 12 declarations…';
      const second = '[1/3] lib/a.dart';
      console()
        ..configure(progress: true)
        ..log(record(first))
        ..log(record('detail', .FINE))
        ..log(record(second))
        ..output('findings');
      // Padding blanks the rest of the longer first line.
      check('$err').equals(
        '\r$first\r$second${' ' * (first.length - second.length)}\r${' ' * second.length}\r',
      );
      check('$out').equals('findings\n');
    });

    test('is cleared before a warning, and only once', () {
      console()
        ..configure(progress: true)
        ..log(record('Opening'))
        ..log(record('odd', .WARNING))
        ..clearProgress();
      check('$err').equals('\rOpening\r       \rwarning: odd\n');
    });

    test('is cleared before a question', () {
      console(answers: ['n'])
        ..configure(progress: true)
        ..log(record('Opening'))
        ..confirm('Remove?');
      check('$err').equals('\rOpening\r       \rRemove? [y/N] ');
    });

    test('clears with an escape where styling is on', () {
      console(ansi: true)
        ..configure(progress: true)
        ..log(record('Opening'))
        ..clearProgress();
      check('$err').endsWith('\r\x1b[2K');
    });

    test('is cut to the terminal width', () {
      console(width: 10)
        ..configure(progress: true)
        ..log(record('0123456789abc'));
      check('$err').equals('\r01234567…');
    });

    test('is cut when it is exactly as wide as the terminal', () {
      console(width: 10)
        ..configure(progress: true)
        ..log(record('0123456789'));
      check('$err').equals('\r01234567…');
    });

    test('gives way to verbose', () {
      console()
        ..configure(progress: true, verbose: true)
        ..log(record('Opening'));
      check(
        '$err',
      ).matchesPattern(RegExp(r'^\[ +\d+\.\ds\] \[finder\]  Opening\n$'));
    });
  });

  group('confirm', () {
    test('asks on stderr, after the preamble, and reads the answer', () {
      final c = console(answers: ['y']);
      check(c.confirm('Remove 2?', preamble: 'findings')).isTrue;
      check('$err').equals('findings\nRemove 2? [y/N] ');
      check('$out').isEmpty;
    });

    test('anything but yes is a no', () {
      final c = console(answers: ['', 'nope']);
      // The third question gets no answer at all.
      check([
        for (var i = 0; i < 3; i++) c.confirm('Remove?'),
      ]).deepEquals([false, false, false]);
    });
  });
}
