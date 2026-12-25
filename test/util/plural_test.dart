import 'package:checks/checks.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('`plural` and `pluralWord` use the singular only for exactly one', () {
    const expected = {
      0: ('0 entries', 'are'),
      1: ('1 entry', 'is'),
      2: ('2 entries', 'are'),
    };
    check({
      for (final count in expected.keys)
        count: (
          plural(count, 'entry', 'entries'),
          pluralWord(count, 'is', 'are'),
        ),
    }).deepEquals(expected);
  });
}
