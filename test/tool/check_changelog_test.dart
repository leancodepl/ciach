import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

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
    check(
      _errors('''
- New entry,
  on two lines.
  ([#7](https://github.com/leancodepl/ciach/pull/7))'''),
    ).isEmpty;
  });

  test('ignores entries the base already has', () {
    check(changelogErrors(_base, base: _base, pr: 7)).isEmpty;
  });

  test('flags an entry without a link', () {
    check(_errors('- New entry.')).length.equals(1);
  });

  test('flags a link to an issue', () {
    check(
      _errors('- New. ([#7](https://github.com/leancodepl/ciach/issues/7))'),
    ).length.equals(1);
  });

  test('flags a link that is not at the end', () {
    check(
      _errors(
        '- New ([#7](https://github.com/leancodepl/ciach/pull/7)) entry.',
      ),
    ).length.equals(1);
  });

  test('flags a number that differs from the URL', () {
    check(
      _errors('- New. ([#7](https://github.com/leancodepl/ciach/pull/8))'),
    ).length.equals(1);
  });

  test('flags a link to another pull request', () {
    check(
      _errors('- New. ([#6](https://github.com/leancodepl/ciach/pull/6))'),
    ).length.equals(1);
  });

  test('passes an edit of an older entry, which keeps its own link', () {
    // The base has "Old entry. ([#5](…))"; this PR (#7) rewords it.
    check(
      _errors('- Reworded. ([#5](https://github.com/leancodepl/ciach/pull/5))'),
    ).isEmpty;
  });

  test('passes an entry that links its pull request after another one', () {
    check(
      _errors('''
- New.
  ([#6](https://github.com/leancodepl/ciach/pull/6),
  [#7](https://github.com/leancodepl/ciach/pull/7))'''),
    ).isEmpty;
  });

  test('flags several links when none is to its pull request', () {
    check(
      _errors(
        '- New. ([#6](https://github.com/leancodepl/ciach/pull/6), [#8](https://github.com/leancodepl/ciach/pull/8))',
      ),
    ).length.equals(1);
  });

  test('flags several links when one number differs from its URL', () {
    check(
      _errors(
        '- New. ([#6](https://github.com/leancodepl/ciach/pull/6), [#7](https://github.com/leancodepl/ciach/pull/8))',
      ),
    ).length.equals(1);
  });

  test('passes any pull request without --pr', () {
    check(
      _errors(
        '- New. ([#6](https://github.com/leancodepl/ciach/pull/6))',
        pr: null,
      ),
    ).isEmpty;
  });

  test('passes an entry of five short sentences', () {
    check(
      _errors(
        '- Fix one. Fix two. Fix three. Fix four. Fix five. ([#7](https://github.com/leancodepl/ciach/pull/7))',
      ),
    ).isEmpty;
  });

  test(
    'passes an entry of 40 words, with a code span as one word and no link target',
    () {
      check(
        _errors(
          '- ${_words(38)} `a b c` [docs](https://a.b/c d). ([#7](https://github.com/leancodepl/ciach/pull/7))',
        ),
      ).isEmpty;
    },
  );

  test('passes an entry of 40 words with a nested list', () {
    check(
      _errors(
        '- ${_words(20)}\n  - ${_words(20)} ([#7](https://github.com/leancodepl/ciach/pull/7))',
      ),
    ).isEmpty;
  });

  test('flags an entry of 41 words', () {
    check(
      _errors(
        '- ${_words(41)} ([#7](https://github.com/leancodepl/ciach/pull/7))',
      ),
    ).length.equals(1);
  });

  test('flags an entry of 41 words and a missing link twice', () {
    check(_errors('- ${_words(41)}')).length.equals(2);
  });
}

/// [count] words, separated by spaces.
String _words(int count) => List.filled(count, 'word').join(' ');
