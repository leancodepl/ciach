/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:collection/collection.dart';
import 'package:petitparser/petitparser.dart';

/// Where the names of `gen-l10n` messages are written.
final class MessageMentions {
  MessageMentions._({required this.unmentioned, required this.filesByType});

  /// Looks for the names of [messages] in the text of [dartFiles].
  factory MessageMentions.find({
    required List<Candidate> messages,
    required SourceIndex sources,
    required Iterable<String> dartFiles,
    required Set<String> scannedPaths,
  }) {
    if (messages.isEmpty) {
      return ._(unmentioned: const {}, filesByType: const {});
    }
    final names = {for (final message in messages) message.symbol.name};
    final namesByFile = {
      for (final path in dartFiles)
        path: mentionedNames(
          sources.content(path),
        ).where(names.contains).toSet(),
    };
    final mentioned = namesByFile.values.flattened.toSet();
    return ._(
      unmentioned: {
        for (final message in messages)
          // `mentionedNames` splits a name that has a `$`.
          if (!message.symbol.name.contains(r'$') &&
              !mentioned.contains(message.symbol.name))
            message,
      },
      filesByType: {
        for (final MapEntry(key: type, value: messages)
            in messages
                .groupListsBy((message) => message.containerKey!)
                .entries)
          type: {
            for (final MapEntry(key: path, value: names) in namesByFile.entries)
              if (scannedPaths.contains(path) &&
                  messages.any(
                    (message) => names.contains(message.symbol.name),
                  ))
                path,
          },
      },
    );
  }

  /// The messages whose names no file mentions, which means that nothing uses
  /// them.
  final Set<Candidate> unmentioned;

  /// The scanned files that mention a message of each localizations class.
  /// The uses in an excluded file don't count, so such a file isn't here.
  final Map<DeclKey, Set<String>> filesByType;
}

/// The words in [content], also those in comments and strings, except for the
/// names that `gen-l10n` writes for each message, whether something uses it or
/// not: in its declaration, which is in the file of every locale, and in the
/// comment for a message without a description.
Iterable<String> mentionedNames(String content) =>
    _words.parse(content).value.nonNulls;

final _name = word().plusString();
final _blanks = anyOf(' \t').plusString();

/// The names that `gen-l10n` writes. A declaration has to be on one line, so
/// that a comment that ends with `get` doesn't hide a use on the next line.
final _generatedName = [
  string('No description provided for @') & _name,
  string('get') & _blanks & _name,
  string('String') &
      _blanks &
      (string('get') & word().not()).not() &
      _name &
      char('('),
].toChoiceParser();

/// Each word of a text, or `null` for a [_generatedName] and for the text
/// between words.
final Parser<List<String?>> _words = [
  _generatedName.map((_) => null),
  _name,
  word().neg().plusString().map((_) => null),
].toChoiceParser().star();
