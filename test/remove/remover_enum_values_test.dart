import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/findings_in_source.dart';
import '../support/package_removal.dart';

/// `--remove` on enum values: the commas, `;` and members around them.
void main() {
  /// Returns [source] after the removal of its enum values [names].
  String without(List<String> names, String source) => removeFrom(source, [
    for (final name in names) findingOf(source, name, isEnumValue: true),
  ]);

  test('a value on a line of its own goes with its line and its comma', () {
    check(
      without(
        ['south'],
        '''
enum Direction {
  north,
  south,
  east,
}
''',
      ),
    ).equals('''
enum Direction {
  north,
  east,
}
''');
  });

  test('the last value goes when it has no trailing comma', () {
    check(
      without(
        ['south'],
        '''
enum Direction {
  north,
  south
}
''',
      ),
    ).equals('''
enum Direction {
  north}
''');
  });

  test('values of an enum on one line go with one separator comma each', () {
    const expected = {
      'b': 'enum E { a, c, d }\n',
      'd': 'enum E { a, b, c }\n',
      'b d': 'enum E { a, c }\n',
      'b c': 'enum E { a, d }\n',
      'c d': 'enum E { a, b }\n',
      'a b': 'enum E { c, d }\n',
    };
    check({
      for (final names in expected.keys)
        names: without(names.split(' '), 'enum E { a, b, c, d }\n'),
    }).deepEquals(expected);
  });

  test('the comments and annotations above an enum on one line stay', () {
    const headers = [
      '/// Doc comment on the enum type.\n',
      '// Ordered from least to most precise.\n@immutable\n',
    ];
    check({
      for (final header in headers)
        header: [
          for (final names in [
            ['high'],
            ['high', 'medium'],
          ])
            without(names, '${header}enum Accuracy { best, high, medium }\n'),
        ],
    }).deepEquals({
      for (final header in headers)
        header: [
          '${header}enum Accuracy { best, medium }\n',
          '${header}enum Accuracy { best }\n',
        ],
    });
  });

  // An enum without values is invalid Dart. The finder blocks the removal of
  // all of them, so these cases only show that no comma or name stays.
  test('removing every value leaves an empty body', () {
    const expected = {
      '''
enum E {
  a,
  b,
  c,
}
''': '''
enum E {
}
''',
      'enum E { a, b, c }\n': 'enum E {  }\n',
    };
    check({
      for (final source in expected.keys)
        source: without(['a', 'b', 'c'], source),
    }).deepEquals(expected);
  });

  test('the `;` after the values and the members after it stay', () {
    const expected = {
      '''
enum E {
  a,
  b;

  const E();
  int get v => 0;
}
''': '''
enum E {
  a;

  const E();
  int get v => 0;
}
''',
      '''
enum E {
  a,
  b,
  c;

  int get v => 0;
}
''': '''
enum E {
  a,
  c;

  int get v => 0;
}
''',
      'enum E { a, b; final int x = 0; }\n': 'enum E { a; final int x = 0; }\n',
    };
    check({
      for (final source in expected.keys) source: without(['b'], source),
    }).deepEquals(expected);
  });
}
