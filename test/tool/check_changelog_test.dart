import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../../tool/check_changelog.dart';

const _pulls = 'https://github.com/leancodepl/ciach/pull';

const _base =
    '''
## Unreleased

- Old entry without a link.
- Old entry. ([#5]($_pulls/5))
''';

const _noLink =
    'Does not end with ([#N]($_pulls/N)), N being its pull request:';

void main() {
  test('a new entry ends with a link to its pull request, #7', () {
    _checkErrors(const {
      '- New entry.\n  ([#7]($_pulls/7))': [],
      '- New entry.': [_noLink],
      // The link is to an issue.
      '- New. ([#7](https://github.com/leancodepl/ciach/issues/7))': [_noLink],
      // The link is not at the end.
      '- New ([#7]($_pulls/7)) entry.': [_noLink],
      // The number differs from the URL.
      '- New. ([#7]($_pulls/8))': [_noLink],
      '- New. ([#6]($_pulls/6))': ['Links #6 instead of #7:'],
      // The base has "Old entry. ([#5](…))", which this entry rewords.
      '- Reworded. ([#5]($_pulls/5))': [],
      '- New. ([#6]($_pulls/6),\n  [#7]($_pulls/7))': [],
      '- New. ([#6]($_pulls/6), [#8]($_pulls/8))': [
        'Links #6, #8 instead of #7:',
      ],
      '- New. ([#6]($_pulls/6), [#7]($_pulls/8))': [_noLink],
    });
  });

  test('without `--pr`, a new entry may link any pull request', () {
    check(_errors('- New. ([#6]($_pulls/6))', pr: null)).isEmpty;
  });

  test('a new entry has at most 40 words', () {
    const tooLong = 'Has 41 words, more than 40:';
    const link = '([#7]($_pulls/7))';

    _checkErrors({
      '- Fix one. Fix two. Fix three. Fix four. Fix five. $link': [],
      // A code span is one word, and the target of a link is none.
      '- ${_words(38)} `a b c` [docs](https://a.b/c d). $link': [],
      '- ${_words(20)}\n  - ${_words(20)} $link': [],
      '- ${_words(41)} $link': [tooLong],
      '- ${_words(41)}': [_noLink, tooLong],
    });
  });

  test('ignores the entries that the base already has', () {
    check(changelogErrors(_base, base: _base, pr: 7)).isEmpty;
  });
}

/// Checks the [_errors] of each key of [expected].
void _checkErrors(Map<String, List<String>> expected) => check({
  for (final entry in expected.keys) entry: _errors(entry),
}).deepEquals(expected);

/// Returns the first line of each error in a changelog that adds [entry] to
/// [_base]. The other lines repeat the entry.
List<String> _errors(String entry, {int? pr = 7}) => [
  for (final error in changelogErrors('$_base$entry\n', base: _base, pr: pr))
    error.split('\n').first,
];

/// [count] words, separated by spaces.
String _words(int count) => List.filled(count, 'word').join(' ');
