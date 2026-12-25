import 'package:checks/checks.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('uses the singular only for exactly one', () {
    check(plural(0, 'file', 'files')).equals('0 files');
    check(plural(1, 'file', 'files')).equals('1 file');
    check(plural(2, 'entry', 'entries')).equals('2 entries');
  });

  test('picks the word alone', () {
    check(pluralWord(1, 'is', 'are')).equals('is');
    check(pluralWord(2, 'is', 'are')).equals('are');
  });
}
