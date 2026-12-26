import 'package:checks/checks.dart';
import 'package:ciach/src/util/whitespace.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('previousNonWhitespace and nextNonWhitespace', () {
    test('find the first character of the content', () {
      check(previousNonWhitespace('a \t\n', 4)).equals(0);
      check(previousNonWhitespace('ab', 2)).equals(1);
      check(nextNonWhitespace(' \r a', 0)).equals(3);
    });

    test('are `null` when only whitespace is left', () {
      check(previousNonWhitespace(' a', 1)).isNull;
      check(nextNonWhitespace('a  ', 1)).isNull;
    });
  });
}
