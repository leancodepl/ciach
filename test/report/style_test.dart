import 'package:checks/checks.dart';
import 'package:ciach/src/report/style.dart';
import 'package:test/scaffolding.dart';

void main() {
  const on = Style(enabled: true);

  test('plain leaves text alone', () {
    check(Style.plain.errorLabel('error:')).equals('error:');
    check(Style.plain.note('x')).equals('x');
  });

  test('roles reset only what they set, so they nest', () {
    check(on.path('x')).equals('\x1b[1mx\x1b[22m');
    check(on.errorLabel('x')).equals('\x1b[1m\x1b[31mx\x1b[39m\x1b[22m');
    check(
      on.note('a ${on.kind('b')} c'),
    ).equals('\x1b[2ma \x1b[36mb\x1b[39m c\x1b[22m');
  });

  test('empty text gets no escapes', () {
    check(on.heading('')).equals('');
  });

  group('shouldStyle', () {
    bool decide({bool? color, bool ansi = true, String? noColor}) =>
        Style.shouldStyle(
          color: color,
          supportsAnsiEscapes: ansi,
          environment: {'NO_COLOR': ?noColor},
        );

    test('follows the stream when nobody asked', () {
      check(decide()).isTrue;
      check(decide(ansi: false)).isFalse;
    });

    test('NO_COLOR turns auto off, but not an explicit --color', () {
      check(decide(noColor: '1')).isFalse;
      check(decide(noColor: '')).isTrue;
      check(decide(color: true, noColor: '1')).isTrue;
    });

    test('--color and --no-color win over the stream', () {
      check(decide(color: true, ansi: false)).isTrue;
      check(decide(color: false)).isFalse;
    });
  });
}
