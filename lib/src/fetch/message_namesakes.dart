/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/message_mentions.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/patterns.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Returns the ones of [messages] that nothing uses, although [mentions] has
/// their names, because the names belong to other declarations. Most messages
/// with a common name, such as `save`, are like that, and the server takes
/// long to search for the references of each one.
///
/// Code can use a message `save` in two ways:
///
/// - After a dot, as in `l10n.save`. The server is asked what each such name
///   refers to.
/// - Without a dot, in a subclass of the localizations class, in an extension
///   on it, or in a pattern such as `Strings(:save)`. The file then has the
///   name of the class, of a subtype or of an alias, so the server is asked
///   only about the names in such files.
///
/// A message is left out when the server can't tell what one of the names
/// refers to, or when a doc comment may refer to the message.
Future<Set<Candidate>> messagesWithNamesakesOnly({
  required LspClient client,
  required SourceIndex sources,
  required List<Candidate> messages,
  required MessageMentions mentions,
  required int concurrency,
}) async {
  final unused = <Candidate>{};
  for (final MapEntry(key: type, value: ofType)
      in messages.groupListsBy((message) => message.container!).entries) {
    final classes = _LocalizationsClasses.find(
      sources,
      type,
      mentions.wordsByFile,
    );
    if (classes == null) {
      continue;
    }
    final names = {for (final message in ofType) message.symbol.name};
    final files = [
      for (final MapEntry(key: path, value: words)
          in mentions.wordsByFile.entries)
        if (words.intersection(names) case final names when names.isNotEmpty)
          _Mentions(
            sources,
            path,
            names: names,
            namesClass: words.any(classes.contains),
          ),
    ];
    final mentioned = files.expand((file) => file.names).toSet();
    final unclear = files.expand((file) => file.unclear).toSet();
    final possibleUses = files
        .expand((file) => file.possibleUses)
        .groupListsBy((use) => use.name);
    final toCheck = ofType
        .where(
          (message) =>
              mentioned.contains(message.symbol.name) &&
              !unclear.contains(message.symbol.name),
        )
        .toList();

    /// Whether the server says that the name at [use] is neither a message nor
    /// an override of one.
    Future<bool> isNamesake(Location use) async {
      try {
        final declarations = await client.definition(
          .parse(use.uri),
          use.range.start,
        );
        return declarations.isNotEmpty &&
            declarations
                .map((declaration) => SourceIndex.pathOf(declaration.uri))
                .none(
                  (path) =>
                      mentions.generatedFiles.contains(path) ||
                      classes.subtypeFiles.contains(path),
                );
      } on LspRequestException {
        return false;
      }
    }

    final areUnused = await mapPooled(toCheck, concurrency, (message) async {
      if (possibleUses[message.symbol.name] case final uses?) {
        for (final use in uses) {
          if (!await isNamesake(use.location)) {
            return false;
          }
        }
      }
      return true;
    });
    unused.addAll([
      for (final (i, message) in toCheck.indexed)
        if (areUnused[i]) message,
    ]);
  }
  return unused;
}

/// The names that handwritten code can use for a localizations class or for a
/// subtype of it.
final class _LocalizationsClasses {
  _LocalizationsClasses._(this._type, this._others, this.subtypeFiles);

  /// Looks for subtypes and aliases of [type] in the files of [wordsByFile].
  /// Returns `null` when ciach can't read the syntax of a file that names one
  /// of these.
  static _LocalizationsClasses? find(
    SourceIndex sources,
    String type,
    Map<String, Set<String>> wordsByFile,
  ) {
    var classes = _LocalizationsClasses._(type, const {}, const {});
    // A subtype can have subtypes and aliases of its own.
    while (true) {
      final files = [
        for (final MapEntry(key: path, value: words) in wordsByFile.entries)
          if (words.any(classes.contains)) path,
      ];
      if (!files.every((path) => sources.tokens(path).isBalanced)) {
        return null;
      }
      final declared = {
        for (final path in files)
          path: classes._declaredIn(sources.tokens(path)).toSet(),
      };
      final others = declared.values.flattened.toSet();
      if (others.length == classes._others.length) {
        return classes;
      }
      classes = ._(type, others, {
        for (final MapEntry(key: path, value: names) in declared.entries)
          if (names.isNotEmpty) path,
      });
    }
  }

  final String _type;

  /// The subtypes and aliases that handwritten code declares.
  final Set<String> _others;

  /// The files that declare the subtypes and aliases in handwritten code.
  final Set<String> subtypeFiles;

  /// Whether [word] names one of the classes, or can be the name of the class
  /// of a locale, such as `StringsEn` for `Strings`.
  bool contains(String word) =>
      _others.contains(word) ||
      word.startsWith(_type) &&
          (word.length == _type.length ||
              word[_type.length] == word[_type.length].toUpperCase());

  /// The names of the types in [tokens] that are a subtype or an alias of one
  /// of the classes, such as `L10n` in `typedef L10n = Strings`.
  Iterable<String> _declaredIn(DartTokens tokens) =>
      DeclarationTokens.from(tokens.all.firstOrNull)
          .where(
            (declaration) =>
                _isTypeAssignment(declaration) && _isIn(declaration.range) ||
                declaration.clauses.any(
                  (clause) =>
                      // An extension on the class is no subtype.
                      !(clause.keyword.lexeme == 'on' &&
                          declaration.hasInHeader('extension')) &&
                      clause.types.any(_isIn),
                ),
          )
          .map((declaration) => declaration.typeName)
          .nonNulls;

  static bool _isTypeAssignment(DeclarationTokens declaration) =>
      declaration.headerEnd?.lexeme == '=' &&
      (declaration.hasInHeader('typedef') || declaration.hasInHeader('class'));

  bool _isIn(TokenRange range) =>
      range.tokens.any((token) => contains(token.lexeme));
}

/// The names of messages in a file.
final class _Mentions {
  _Mentions(
    this._sources,
    this._path, {
    required this.names,
    required bool namesClass,
  }) : _namesClass = namesClass;

  final SourceIndex _sources;
  final String _path;

  /// Also those in comments and strings.
  final Set<String> names;

  /// Whether the file names a localizations class.
  final bool _namesClass;

  DartTokens get _tokens => _sources.tokens(_path);

  /// The names that a doc comment may use for a message, and those in a
  /// pattern such as `Strings(:save)`, where the server returns the new
  /// variable. All names when ciach can't read the syntax of the file.
  Set<String> get unclear => switch (_tokens) {
    DartTokens(isBalanced: false) => names,
    final tokens when _namesClass => {
      for (final comment in tokens.comments)
        for (final link in comment.text.split('[').skip(1))
          ...wordsIn(link.split(']').first).where(names.contains),
      for (final token in tokens.all)
        if (names.contains(token.lexeme) && isShorthandInPattern(token))
          token.lexeme,
    },
    _ => const {},
  };

  /// The names in code that can refer to a message.
  Iterable<({String name, Location location})> get possibleUses => [
    for (final token in _tokens.all)
      if (token.isWord &&
          names.contains(token.lexeme) &&
          (_namesClass || (token.previous?.lexeme.endsWith('.') ?? false)))
        (name: token.lexeme, location: _sources.locationOf(_path, token)),
  ];
}
