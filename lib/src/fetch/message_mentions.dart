/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:petitparser/petitparser.dart';

/// Where the names of `gen-l10n` messages are written.
final class MessageMentions {
  MessageMentions._({
    required this.wordsByFile,
    required this.generatedFiles,
    required this.unmentioned,
    required this.filesByType,
  });

  /// What is known when a file can't be read, or when there are no messages.
  /// The server finds the uses of the messages, if there are any.
  MessageMentions._unknown()
    : this._(
        wordsByFile: const {},
        generatedFiles: const {},
        unmentioned: const {},
        filesByType: const {},
      );

  /// Looks for the names of [messages] in every Dart file under
  /// [analysisRoot] that `gen-l10n` didn't write.
  factory MessageMentions.find({
    required List<Candidate> messages,
    required String analysisRoot,
    required Set<String> scannedPaths,
  }) {
    if (messages.isEmpty) {
      return ._unknown();
    }
    final Set<String> generatedFiles;
    final Map<String, Set<String>> wordsByFile;
    try {
      generatedFiles = {
        for (final template in {for (final message in messages) message.path})
          ..._generatedWith(template),
      };
      wordsByFile = {
        for (final path in allDartFilesUnder(
          analysisRoot,
        ).difference(generatedFiles))
          path: wordsIn(File(path).readAsStringSync()).toSet(),
      };
    } on FileSystemException {
      return ._unknown();
    }
    final mentioned = wordsByFile.values.flattened.toSet();
    return ._(
      wordsByFile: wordsByFile,
      generatedFiles: generatedFiles,
      unmentioned: messages
          .whereNot((message) => mentioned.contains(message.symbol.name))
          .toSet(),
      filesByType: {
        for (final MapEntry(key: type, value: messages)
            in messages
                .groupListsBy((message) => message.containerKey!)
                .entries)
          type: {
            for (final MapEntry(key: path, value: words) in wordsByFile.entries)
              if (scannedPaths.contains(path) &&
                  messages.any(
                    (message) => words.contains(message.symbol.name),
                  ))
                path,
          },
      },
    );
  }

  /// The file at [template] and the files of the locales, which it imports.
  /// Their names start with the name of [template]. An import with another name
  /// can come from the `header` option of `gen-l10n`, and may use messages.
  static Iterable<String> _generatedWith(String template) sync* {
    yield template;
    final prefix = '${p.withoutExtension(template)}_';
    for (final directive in Directive.importsIn(
      File(template).readAsStringSync(),
    )) {
      yield* directive.uris
          .map((uri) => p.normalize(p.join(p.dirname(template), uri)))
          .where((path) => path.startsWith(prefix));
    }
  }

  /// The words of each Dart file, also those in comments and strings. The files
  /// that `gen-l10n` wrote are left out: they declare each message, but use
  /// none.
  final Map<String, Set<String>> wordsByFile;

  /// The files that `gen-l10n` wrote.
  final Set<String> generatedFiles;

  /// The messages whose names no file mentions, which means that nothing uses
  /// them.
  final Set<Candidate> unmentioned;

  /// The scanned files that mention a message of each localizations class.
  /// The uses in an excluded file don't count, so such a file isn't here.
  final Map<DeclKey, Set<String>> filesByType;
}

/// The words in [content], also those in comments and strings. A word with a
/// `$` is followed by its parts, because `$` can start an interpolation:
/// `'$save'` uses `save`.
Iterable<String> wordsIn(String content) => _words
    .parse(content)
    .value
    .nonNulls
    .expand(
      (word) => [
        word,
        if (word.contains(r'$'))
          ...word.split(r'$').where((part) => part.isNotEmpty),
      ],
    );

final _wordCharacter = pattern(r'a-zA-Z0-9_$');

/// Each word of a text, or `null` for the text between words.
final Parser<List<String?>> _words = [
  _wordCharacter.plusString(),
  _wordCharacter.neg().plusString().map((_) => null),
].toChoiceParser().star();
