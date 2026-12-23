import 'package:test/test.dart';

import '../../tool/check_changelog.dart';

const _base = '''
## Unreleased

- Old entry without a link.
- Old entry. ([#5](https://github.com/leancodepl/ciach/pull/5))
''';

List<String> _errors(String added, {int? pr = 7}) =>
    changelogErrors('$_base$added\n', base: _base, pr: pr);

void main() {
  test('passes an entry ending with a link to its pull request', () {
    expect(
      _errors('''
- New entry,
  on two lines.
  ([#7](https://github.com/leancodepl/ciach/pull/7))'''),
      isEmpty,
    );
  });

  test('ignores entries the base already has', () {
    expect(changelogErrors(_base, base: _base, pr: 7), isEmpty);
  });

  test('flags an entry without a link', () {
    expect(_errors('- New entry.'), hasLength(1));
  });

  test('flags a link to an issue', () {
    expect(
      _errors('- New. ([#7](https://github.com/leancodepl/ciach/issues/7))'),
      hasLength(1),
    );
  });

  test('flags a link that is not at the end', () {
    expect(
      _errors(
        '- New ([#7](https://github.com/leancodepl/ciach/pull/7)) entry.',
      ),
      hasLength(1),
    );
  });

  test('flags a number that differs from the URL', () {
    expect(
      _errors('- New. ([#7](https://github.com/leancodepl/ciach/pull/8))'),
      hasLength(1),
    );
  });

  test('flags a link to another pull request', () {
    expect(
      _errors('- New. ([#6](https://github.com/leancodepl/ciach/pull/6))'),
      hasLength(1),
    );
  });

  test('passes an edit of an older entry, which keeps its own link', () {
    // The base has "Old entry. ([#5](…))"; this PR (#7) rewords it.
    expect(
      _errors('- Reworded. ([#5](https://github.com/leancodepl/ciach/pull/5))'),
      isEmpty,
    );
  });

  test('passes an entry that links its pull request after another one', () {
    expect(
      _errors('''
- New.
  ([#6](https://github.com/leancodepl/ciach/pull/6),
  [#7](https://github.com/leancodepl/ciach/pull/7))'''),
      isEmpty,
    );
  });

  test('flags several links when none is to its pull request', () {
    expect(
      _errors(
        '- New. ([#6](https://github.com/leancodepl/ciach/pull/6), [#8](https://github.com/leancodepl/ciach/pull/8))',
      ),
      hasLength(1),
    );
  });

  test('flags several links when one number differs from its URL', () {
    expect(
      _errors(
        '- New. ([#6](https://github.com/leancodepl/ciach/pull/6), [#7](https://github.com/leancodepl/ciach/pull/8))',
      ),
      hasLength(1),
    );
  });

  test('passes any pull request without --pr', () {
    expect(
      _errors(
        '- New. ([#6](https://github.com/leancodepl/ciach/pull/6))',
        pr: null,
      ),
      isEmpty,
    );
  });

  test('passes an entry of five short sentences', () {
    expect(
      _errors(
        '- Fix one. Fix two. Fix three. Fix four. Fix five. ([#7](https://github.com/leancodepl/ciach/pull/7))',
      ),
      isEmpty,
    );
  });

  test(
    'passes an entry of 60 words, with a code span as one word and no link target',
    () {
      expect(
        _errors(
          '- ${_words(58)} `a b c` [docs](https://a.b/c d). ([#7](https://github.com/leancodepl/ciach/pull/7))',
        ),
        isEmpty,
      );
    },
  );

  test('passes an entry of 60 words with a nested list', () {
    expect(
      _errors(
        '- ${_words(30)}\n  - ${_words(30)} ([#7](https://github.com/leancodepl/ciach/pull/7))',
      ),
      isEmpty,
    );
  });

  test('flags an entry of 61 words', () {
    expect(
      _errors(
        '- ${_words(61)} ([#7](https://github.com/leancodepl/ciach/pull/7))',
      ),
      hasLength(1),
    );
  });

  test('flags an entry of 61 words and a missing link twice', () {
    expect(_errors('- ${_words(61)}'), hasLength(2));
  });
}

/// [count] words, separated by spaces.
String _words(int count) => List.filled(count, 'word').join(' ');
