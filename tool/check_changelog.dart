import 'dart:io';

import 'package:collection/collection.dart';
import 'package:config/config.dart';
import 'package:petitparser/petitparser.dart';

/// Checks the CHANGELOG.md entries added since a base revision: each ends with
/// a link to its pull request, `([#N](https://github.com/leancodepl/ciach/pull/N))`,
/// or with links to several, `([#N](…), [#M](…))`, and has at most
/// [_maxWords] words.
///
/// Usage: `dart run tool/check_changelog.dart [--base origin/main] [--pr N]`.
/// With `--pr`, a new entry must link that pull request, unless it rewords an
/// entry of one the base already links.
Future<void> main(List<String> args) async {
  final options = Configuration.resolve(options: _Option.values, args: args);
  final base = await Process.run('git', [
    'show',
    '${options.value(_Option.base)}:CHANGELOG.md',
  ]);
  if (base.exitCode != 0) {
    stderr.write(base.stderr);
    exit(2);
  }
  final errors = changelogErrors(
    File('CHANGELOG.md').readAsStringSync(),
    base: base.stdout as String,
    pr: options.optionalValue(_Option.pr),
  );
  if (errors.isNotEmpty) {
    stderr.writeln(errors.join('\n\n'));
    exit(1);
  }
}

enum _Option<V> implements OptionDefinition<V> {
  base(
    StringOption(
      argName: 'base',
      defaultsTo: 'origin/main',
      helpText: 'The revision to compare CHANGELOG.md with.',
    ),
  ),
  pr(
    IntOption(
      argName: 'pr',
      helpText: 'The pull request that the new entries link.',
    ),
  );

  const _Option(this.option);

  @override
  final ConfigOptionBase<V> option;
}

/// What is wrong with the entries of [changelog] that [base] doesn't have.
List<String> changelogErrors(
  String changelog, {
  required String base,
  int? pr,
}) {
  final old = _entries(base).toSet();
  final linkedBefore = {for (final entry in old) ..._linkedPrs(entry)};
  String? error(String entry) => switch (_linkedPrs(entry)) {
    [] =>
      'Does not end with ([#N]($_pulls/N)), N being its pull request:\n$entry',
    final linked
        when pr != null &&
            !linked.contains(pr) &&
            linked.none(linkedBefore.contains) =>
      'Links ${linked.map((n) => '#$n').join(', ')} instead of #$pr:\n$entry',
    _ => null,
  };
  return [
    for (final entry in _entries(changelog))
      if (!old.contains(entry)) ...[?error(entry), ?_lengthError(entry)],
  ];
}

/// The most words that a new entry has.
const _maxWords = 40;

/// What is wrong with the length of [entry], or `null` when it has at most
/// [_maxWords] words. A code span counts as one word, and link targets, list
/// markers and the closing links don't count.
String? _lengthError(String entry) {
  final words = _word
      .allMatches(
        '\n$entry'
            .replaceFirst(_links.toPattern(), '')
            .replaceAll(_codeSpan, 'code')
            .replaceAll(_linkTarget, ']')
            .replaceAll(_listMarker, '\n'),
      )
      .length;
  return words > _maxWords
      ? 'Has $words words, more than $_maxWords:\n$entry'
      : null;
}

final _codeSpan = (char('`') & pattern('^`').star() & char('`')).toPattern();

/// The `](url)` after the text of a Markdown link.
final _linkTarget = (string('](') & pattern('^)').star() & char(')'))
    .toPattern();

/// The `- ` that starts the entry and each item of a list in it, with the line
/// break before it.
final _listMarker = (char('\n') & whitespace().star() & string('- '))
    .toPattern();

final _word = whitespace().neg().plus();

/// The pull requests linked at the end of [entry], or none when a link's
/// number differs from its URL.
List<int> _linkedPrs(String entry) {
  final links = _links.allMatches(entry).firstOrNull ?? const [];
  return links.every((link) => link.number == link.url)
      ? [for (final link in links) link.number]
      : const [];
}

const _pulls = 'https://github.com/leancodepl/ciach/pull';

final _number = digit().plusString().map(int.parse);

/// A link to a pull request, `[#N](…/pull/N)`, with both of its numbers.
final _link = seq2(
  _number.skip(before: string('[#'), after: string('](')),
  _number.skip(before: string('$_pulls/'), after: char(')')),
).map2((number, url) => (number: number, url: url));

/// The links that end an entry, in parentheses and separated by commas, also
/// across lines.
final _links = _link
    .plusSeparated(char(',') & whitespace().plus())
    .map((links) => links.elements)
    .skip(before: char('('), after: char(')').end());

/// The `- ` list items, each with its continuation lines.
Iterable<String> _entries(String changelog) sync* {
  final entry = StringBuffer();
  for (final line in changelog.split('\n')) {
    if (entry.isNotEmpty && line.startsWith('  ')) {
      entry.write('\n$line');
      continue;
    }
    if (entry.isNotEmpty) {
      yield entry.toString();
      entry.clear();
    }
    if (line.startsWith('- ')) {
      entry.write(line);
    }
  }
  if (entry.isNotEmpty) {
    yield entry.toString();
  }
}
