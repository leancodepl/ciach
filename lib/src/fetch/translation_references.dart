/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/project_config/test_files.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/patterns.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location;

final _log = Logger('ciach.finder');

/// Finds the references of the messages of `gen-l10n`.
///
/// There can be thousands of messages, each with an override for every locale,
/// which makes the server slow to find their references. So ciach asks it what
/// each name that is spelled like a message refers to, and asks for the
/// references only when an answer isn't clear.
final class TranslationReferences {
  TranslationReferences({
    required HierarchyLookup hierarchies,
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required String analysisRoot,
    required int concurrency,
  }) : _hierarchies = hierarchies,
       _sources = sources,
       _fetch = fetch,
       _analysisRoot = analysisRoot,
       _concurrency = concurrency;

  final HierarchyLookup _hierarchies;
  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final String _analysisRoot;
  final int _concurrency;

  /// Returns the references of [messages], without the messages whose
  /// references the server failed to find.
  Future<FetchedCandidates> of(
    List<Candidate> messages, {
    required Set<String> scannedPaths,
  }) async {
    if (messages.isEmpty) {
      return .empty;
    }
    _log.info(
      'Looking up uses of ${plural(messages.length, 'translation', 'translations')}…',
    );
    final files = await _handwrittenFiles(messages);
    if (files == null) {
      return .new(await _serverReferences(messages));
    }
    final mentions = _mentionsOf(messages, files, scannedPaths: scannedPaths);
    final used = <Candidate>{};

    /// Whether each mention is a use, as [isUse] says. A message that is known
    /// to be used isn't checked any further.
    Future<List<bool?>> check(Future<bool?> Function(_Mention) isUse) =>
        mapPooled(mentions, _concurrency, (mention) async {
          if (used.contains(mention.message)) {
            return false;
          }
          final result = await isUse(mention);
          if ((result ?? false) && mention.provesUse) {
            used.add(mention.message);
          }
          return result;
        });

    // Few messages are used only through an override or in a pattern, which
    // takes the server longer to find out.
    final direct = await check(_isDirectUse);
    final any = await check(_isUse);
    final uses = {for (final message in messages) message: <Location>[]};
    final unclear = <Candidate>{};
    for (final (i, mention) in mentions.indexed) {
      switch ((direct[i], any[i])) {
        case (true, _) || (_, true):
          uses[mention.message]!.add(mention.location);
        case (_, null):
          unclear.add(mention.message);
        case _:
      }
    }
    return .new({
      ...uses,
      ...await _serverReferences(unclear.difference(used).toList()),
    }, probed: used);
  }

  Future<Map<Candidate, List<Location>>> _serverReferences(
    List<Candidate> messages,
  ) => _fetch.referencesWithTokensOf(
    messages,
    totalFiles: messages.map((message) => message.path).toSet().length,
  );

  /// Returns the Dart files under the analysis root that `gen-l10n` didn't
  /// write, and caches their semantic tokens. The files of `gen-l10n` declare
  /// [messages], but use none. Returns `null` when a file can't be read.
  Future<Set<String>?> _handwrittenFiles(List<Candidate> messages) async {
    final Set<String> files;
    try {
      files = allDartFilesUnder(_analysisRoot).difference({
        for (final template in {for (final message in messages) message.path})
          ...generatedWith(template),
      });
      await _fetch.semanticTokensOf(files);
    } on FileSystemException {
      return null;
    }
    final haveTokens = files.every(
      (path) =>
          _sources.semanticTokens(path)!.isNotEmpty ||
          _sources.tokens(path).all.isEmpty,
    );
    return haveTokens ? files : null;
  }

  /// Returns where the names of [messages] are written in [files]. The files
  /// that ciach scans come first, without the tests, because one use there
  /// proves a message used. The names in one file stay together, because the
  /// server then answers about three times faster.
  List<_Mention> _mentionsOf(
    List<Candidate> messages,
    Set<String> files, {
    required Set<String> scannedPaths,
  }) {
    final byName = messages.groupListsBy((message) => message.symbol.name);
    final testFiles = TestFiles();
    final live = files
        .intersection(scannedPaths)
        .whereNot(testFiles.contains)
        .toSet();
    return [
      for (final path in [...live, ...files.difference(live)])
        for (final token in _sources.semanticTokens(path)!)
          if (byName[token.text] case final messages?)
            for (final message in messages)
              .new(
                message,
                path,
                token,
                provesUse:
                    live.contains(path) &&
                    !_sources.isDocLine(path, token.line),
              ),
    ];
  }

  /// Whether [mention] refers to the declaration of its message in the
  /// localizations class.
  Future<bool> _isDirectUse(_Mention mention) async =>
      mention.isOfMember &&
      (await _fetch.definitions[mention.location]).any(
        mention.message.isNamedAt,
      );

  /// Whether [mention] refers to its message or to an override of it, or `null`
  /// when the server can't tell.
  Future<bool?> _isUse(_Mention mention) async {
    try {
      if (mention.isOfVariable) {
        return await _isReadInPattern(mention);
      }
      if (!mention.isOfMember) {
        return false;
      }
      final declarations = await _fetch.definitions[mention.location];
      if (declarations.isEmpty) {
        return null;
      }
      for (final declaration in declarations) {
        if (mention.message.isNamedAt(declaration) ||
            await _overridesMessage(mention.message, declaration)) {
          return true;
        }
      }
      return false;
    } on LspRequestException {
      return null;
    }
  }

  Future<bool> _overridesMessage(
    Candidate message,
    Location declaration,
  ) async {
    final path = SourceIndex.filePathOf(declaration.uri);
    // A package outside the analysis root declares no override.
    return path != null &&
        p.isWithin(_analysisRoot, path) &&
        await _hierarchies.overridesMemberOf(
          message.parent!.nameLocation,
          member: declaration,
        );
  }

  /// Whether a pattern such as `Strings(:save)` reads the message of [variable]
  /// into the variable with the same name. The server says only that the name
  /// refers to the variable, so it is asked what `Strings` refers to.
  Future<bool?> _isReadInPattern(_Mention variable) async {
    final path = variable.path;
    final token = _sources.tokenAt(path, variable.token.start);
    if (token == null) {
      return null;
    }
    if (!isInferredGetterName(token)) {
      return false;
    }
    final type = switch (token.opener?.previous) {
      Token(lexeme: '>', :final partner?) => partner.previous,
      final previous => previous,
    };
    if (type == null ||
        !type.isWord ||
        (_sources.semanticTokenOf(path, type)?.isKeyword ?? false)) {
      // The pattern reads a record.
      return false;
    }
    return await _hierarchies.isSubtypeAt(
      _sources.locationOf(path, type),
      type: variable.message.parent!.nameLocation,
    );
  }
}

/// A place where the name of a message is written.
final class _Mention {
  _Mention(this.message, this.path, this.token, {required this.provesUse});

  final Candidate message;
  final String path;
  final SemanticToken token;

  /// Whether the message is used when this refers to it. A use in a test, a
  /// doc comment or a file that ciach doesn't scan isn't enough.
  final bool provesUse;

  late final location = Location(uri: '${File(path).uri}', range: token.range);

  bool get isOfVariable => const {'variable', 'parameter'}.contains(token.type);

  /// Whether this is the name of an instance member after a value whose type
  /// is known. After a `dynamic` value, the type of the token is `source`.
  bool get isOfMember =>
      const {'property', 'method'}.contains(token.type) &&
      !token.isDeclaration &&
      !token.modifiers.contains('static');
}
