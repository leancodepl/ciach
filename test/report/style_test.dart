import 'package:checks/checks.dart';
import 'package:ciach/src/report/style.dart';
import 'package:test/scaffolding.dart';

void main() {
  const on = Style(enabled: true);

  test('plain leaves text alone', () {
    check((
      Style.plain.errorLabel('error:'),
      Style.plain.note('x'),
    )).equals(('error:', 'x'));
  });

  test('roles reset only what they set, so they nest', () {
    check((
      on.path('x'),
      on.errorLabel('x'),
      on.note('a ${on.kind('b')} c'),
    )).equals((
      '\x1b[1mx\x1b[22m',
      '\x1b[1m\x1b[31mx\x1b[39m\x1b[22m',
      '\x1b[2ma \x1b[36mb\x1b[39m c\x1b[22m',
    ));
  });

  test('empty text gets no escapes', () {
    check(on.heading('')).equals('');
  });

  test('`shouldStyle` follows `--color`, then `NO_COLOR`, then the stream', () {
    const expected = {
      (color: null, noColor: null, ansi: true): true,
      (color: null, noColor: null, ansi: false): false,
      (color: null, noColor: '1', ansi: true): false,
      (color: null, noColor: '', ansi: true): true,
      (color: true, noColor: '1', ansi: true): true,
      (color: true, noColor: null, ansi: false): true,
      (color: false, noColor: null, ansi: true): false,
    };

    check({
      for (final (:color, :noColor, :ansi) in expected.keys)
        (color: color, noColor: noColor, ansi: ansi): Style.shouldStyle(
          color: color,
          supportsAnsiEscapes: ansi,
          environment: {'NO_COLOR': ?noColor},
        ),
    }).deepEquals(expected);
  });
}
