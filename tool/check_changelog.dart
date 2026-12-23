import 'dart:io';

import 'package:collection/collection.dart';
import 'package:config/config.dart';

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

/// The most words that an entry has, which every entry before this check
/// fits in.
const _maxWords = 60;

/// What is wrong with the length of [entry], or `null` when it has at most
/// [_maxWords] words. A code span counts as one word, and link targets, list
/// markers and the closing links don't count.
String? _lengthError(String entry) {
  final words = _word
      .allMatches(
        entry
            .replaceFirst(_links, '')
            .replaceAll(_codeSpan, 'code')
            .replaceAll(_linkTarget, '')
            .replaceAll(_listMarker, ''),
      )
      .length;
  return words > _maxWords
      ? 'Has $words words, more than $_maxWords:\n$entry'
      : null;
}

final _codeSpan = RegExp('`[^`]*`');

/// The `(url)` after the text of a Markdown link.
final _linkTarget = RegExp(r'(?<=\])\([^)]*\)');

/// The `- ` that starts the entry and each item of a list in it.
final _listMarker = RegExp(r'^\s*- ', multiLine: true);

final _word = RegExp(r'\S+');

/// The pull requests linked at the end of [entry], or none when a link's
/// number differs from its URL.
List<int> _linkedPrs(String entry) {
  final links = [
    for (final link in _link.allMatches(
      _links.firstMatch(entry)?.namedGroup('links') ?? '',
    ))
      (number: link.namedGroup('number')!, url: link.namedGroup('url')!),
  ];
  return links.every((link) => link.number == link.url)
      ? [for (final link in links) .parse(link.number)]
      : const [];
}

const _pulls = 'https://github.com/leancodepl/ciach/pull';

/// A link to a pull request, `[#N](…/pull/N)`, with the pattern that
/// [number] returns for each of its two numbers, `number` and `url`.
String _linkPattern(String Function(String name) number) =>
    '\\[#${number('number')}\\]\\(${RegExp.escape(_pulls)}/${number('url')}\\)';

final _link = RegExp(_linkPattern((name) => '(?<$name>\\d+)'));

final _anyLink = _linkPattern((_) => r'\d+');

/// The links that end an entry, in parentheses and separated by commas, also
/// across lines.
final _links = RegExp(
  r'\((?<links>(?:' + _anyLink + r')(?:,\s+' + _anyLink + r')*)\)$',
);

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
