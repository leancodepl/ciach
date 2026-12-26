import 'package:ciach/src/util/whitespace.dart';
import 'package:test/test.dart';

void main() {
  group('previousNonWhitespace and nextNonWhitespace', () {
    test('find the first character of the content', () {
      expect(previousNonWhitespace('a \t\n', 4), 0);
      expect(previousNonWhitespace('ab', 2), 1);
      expect(nextNonWhitespace(' \r a', 0), 3);
    });

    test('are `null` when only whitespace is left', () {
      expect(previousNonWhitespace(' a', 1), isNull);
      expect(nextNonWhitespace('a  ', 1), isNull);
    });
  });
}
